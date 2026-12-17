{
  description = "Agent Flakes Collection and Management Tools";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      utils,
    }@inputs:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      junieOutputs = import ./pkgs/agents/junie/outputs.nix inputs;
      cortexCodeOutputs = import ./pkgs/agents/cortex-code/outputs.nix inputs;
      codexAcpOutputs = import ./pkgs/acp/codex-acp/outputs.nix inputs;
      airCliOutputs = import ./pkgs/tools/air-cli/outputs.nix inputs;
    in
    utils.lib.eachSystem supportedSystems (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfreePredicate =
            pkg:
            builtins.elem (nixpkgs.lib.getName pkg) [
              "junie"
              "cortex-code"
              "air-cli"
            ];
        };

        updateRuntimeInputs = [
          pkgs.jq
          pkgs.curl
          pkgs.git
          pkgs.coreutils
          pkgs.gnused
          pkgs.gnugrep
          pkgs.gawk
          pkgs.findutils
          pkgs.gh
        ];

        devTools = [
          pkgs.scc
          pkgs.shellcheck
          pkgs.shfmt
          pkgs.nixfmt
          pkgs.statix
          pkgs.deadnix
          pkgs.nixf-diagnose
          pkgs.nixd
        ];

        treefmtConfig = pkgs.writeText "treefmt.toml" ''
          on-unmatched = "info"

          [formatter.nixfmt]
          command = "${pkgs.lib.getExe pkgs.nixfmt}"
          includes = ["*.nix"]

          [formatter.shfmt]
          command = "${pkgs.lib.getExe pkgs.shfmt}"
          options = ["-w"]
          includes = ["*.sh"]
        '';

        mkUpdateApp = name: description: scriptBody: {
          type = "app";
          meta = {
            inherit description;
          };
          program = pkgs.lib.getExe (
            pkgs.writeShellApplication {
              inherit name;
              runtimeInputs = updateRuntimeInputs;
              text = ''
                if ! command -v nix >/dev/null 2>&1; then
                  echo "Error: nix not found in PATH" >&2
                  exit 1
                fi
                REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
                cd "$REPO_ROOT"
                ${scriptBody}
              '';
            }
          );
        };
      in
      {
        # Aggregate packages from shared sub-flake outputs
        packages = {
          inherit (junieOutputs.packages.${system}) junie;
          inherit (cortexCodeOutputs.packages.${system}) cortex-code;
          inherit (codexAcpOutputs.packages.${system}) codex-acp;
          inherit (airCliOutputs.packages.${system}) air-cli;
          default = junieOutputs.packages.${system}.junie;
        };

        # Unified formatter (`nix fmt`): RFC 166 for Nix (nixfmt) and Google style for Bash (shfmt)
        formatter = pkgs.writeShellApplication {
          name = "treefmt";
          runtimeInputs = [
            pkgs.treefmt
            pkgs.nixfmt
            pkgs.shfmt
          ];
          text = ''
            exec treefmt --config-file ${treefmtConfig} "$@"
          '';
        };

        # Pure formatting and static-analysis checks run by `nix flake check`
        checks = {
          nix-format = pkgs.runCommandLocal "check-nix-format" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
            cd ${self}
            find . -name '*.nix' -exec nixfmt --check {} +
            touch "$out"
          '';

          nix-statix = pkgs.runCommandLocal "check-nix-statix" { nativeBuildInputs = [ pkgs.statix ]; } ''
            cd ${self}
            statix check .
            touch "$out"
          '';

          nix-deadnix = pkgs.runCommandLocal "check-nix-deadnix" { nativeBuildInputs = [ pkgs.deadnix ]; } ''
            deadnix --fail --warn-used-underscore ${self}
            touch "$out"
          '';

          nix-diagnose =
            pkgs.runCommandLocal "check-nix-diagnose" { nativeBuildInputs = [ pkgs.nixf-diagnose ]; }
              ''
                cd ${self}
                find . -name '*.nix' -exec nixf-diagnose {} +
                touch "$out"
              '';

          shell-format = pkgs.runCommandLocal "check-shell-format" { nativeBuildInputs = [ pkgs.shfmt ]; } ''
            cd ${self}
            shfmt -d scripts
            touch "$out"
          '';

          shellcheck = pkgs.runCommandLocal "check-shellcheck" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
            cd ${self}
            shellcheck scripts/*.sh scripts/lib/*.sh
            touch "$out"
          '';
        };

        # Aggregated devShell with repository management and development tools
        devShells.default = pkgs.mkShell {
          name = "flakes-management-shell";
          packages = updateRuntimeInputs ++ devTools;

          shellHook = ''
            echo "Nix Flakes Management Shell"
            echo "Available commands: nix run .#update-flakes, nix run .#ci-update-flakes, nix run .#update-junie, nix run .#update-cortex-code, nix run .#update-codex-acp, nix run .#update-air-cli"
            echo "Dev tools: scc, shellcheck, shfmt, nixfmt, statix, deadnix, nixf-diagnose, nixd (run 'nix fmt' / 'nix flake check')"
          '';
        };

        # Apps for management tasks
        apps = {
          update-flakes = mkUpdateApp "update-flakes" "Update all agent flakes and lockfiles" ''
            echo "Updating all flakes..."
            SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_junie.sh
            SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_cortex_code.sh
            SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_codex_acp.sh
            SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_air_cli.sh
            echo "Updating root flake lock..."
            nix flake update
            echo "All flakes updated."
          '';

          ci-update-flakes =
            mkUpdateApp "ci-update-flakes"
              "Run isolated per-flake updates, build verification, and AI failure triage"
              ''
                exec bash scripts/ci_update_and_triage.sh "$@"
              '';

          update-junie = mkUpdateApp "update-junie" "Update the Junie agent flake metadata and locks" ''
            exec bash scripts/update_junie.sh
          '';

          update-cortex-code =
            mkUpdateApp "update-cortex-code" "Update the Cortex Code agent flake metadata and locks"
              ''
                exec bash scripts/update_cortex_code.sh
              '';

          update-codex-acp =
            mkUpdateApp "update-codex-acp" "Update the OpenAI Codex ACP flake metadata and locks"
              ''
                exec bash scripts/update_codex_acp.sh
              '';

          update-air-cli =
            mkUpdateApp "update-air-cli" "Update the JetBrains Air CLI flake metadata and locks"
              ''
                exec bash scripts/update_air_cli.sh
              '';
        };
      }
    )
    // {
      # Aggregate Home Manager modules from shared sub-flake outputs
      homeManagerModules = {
        inherit (junieOutputs.homeManagerModules) junie;
        inherit (cortexCodeOutputs.homeManagerModules) cortex-code;
        inherit (codexAcpOutputs.homeManagerModules) codex-acp;
        inherit (airCliOutputs.homeManagerModules) air-cli;
      };

      # Aggregate Overlays from shared sub-flake outputs
      overlays =
        let
          inherit (junieOutputs.overlays) junie;
          inherit (cortexCodeOutputs.overlays) cortex-code;
          inherit (codexAcpOutputs.overlays) codex-acp;
          inherit (airCliOutputs.overlays) air-cli;
        in
        {
          inherit
            junie
            cortex-code
            codex-acp
            air-cli
            ;
          default = nixpkgs.lib.composeManyExtensions [
            junie
            cortex-code
            codex-acp
            air-cli
          ];
        };
    };
}
