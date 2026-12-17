{
  description = "Agent Flakes Collection and Management Tools";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, utils }@inputs:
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
    utils.lib.eachSystem supportedSystems (system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) [ "junie" "cortex-code" "air-cli" ];
        };

        updateRuntimeInputs = with pkgs; [
          jq
          curl
          git
          coreutils
          gnused
          gnugrep
          gawk
          findutils
          gh
        ];

        devTools = with pkgs; [
          scc
          shellcheck
        ];

        mkUpdateApp = name: description: scriptBody: {
          type = "app";
          meta = { inherit description; };
          program = "${pkgs.writeShellApplication {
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
          }}/bin/${name}";
        };
      in
      {
        # Aggregate packages from shared sub-flake outputs
        packages = {
          junie = junieOutputs.packages.${system}.junie;
          cortex-code = cortexCodeOutputs.packages.${system}.cortex-code;
          codex-acp = codexAcpOutputs.packages.${system}.codex-acp;
          air-cli = airCliOutputs.packages.${system}.air-cli;
          default = junieOutputs.packages.${system}.junie;
        };

        # Aggregated devShell with repository management and development tools
        devShells.default = pkgs.mkShell {
          name = "flakes-management-shell";
          packages = updateRuntimeInputs ++ devTools;

          shellHook = ''
            echo "Nix Flakes Management Shell"
            echo "Available commands: nix run .#update-flakes, nix run .#ci-update-flakes, nix run .#update-junie, nix run .#update-cortex-code, nix run .#update-codex-acp, nix run .#update-air-cli"
            echo "Dev tools: scc, shellcheck"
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

          ci-update-flakes = mkUpdateApp "ci-update-flakes" "Run isolated per-flake updates, build verification, and AI failure triage" ''
            exec bash scripts/ci_update_and_triage.sh "$@"
          '';

          update-junie = mkUpdateApp "update-junie" "Update the Junie agent flake metadata and locks" ''
            exec bash scripts/update_junie.sh
          '';

          update-cortex-code = mkUpdateApp "update-cortex-code" "Update the Cortex Code agent flake metadata and locks" ''
            exec bash scripts/update_cortex_code.sh
          '';

          update-codex-acp = mkUpdateApp "update-codex-acp" "Update the OpenAI Codex ACP flake metadata and locks" ''
            exec bash scripts/update_codex_acp.sh
          '';

          update-air-cli = mkUpdateApp "update-air-cli" "Update the JetBrains Air CLI flake metadata and locks" ''
            exec bash scripts/update_air_cli.sh
          '';
        };
      }
    ) // {
      # Aggregate Home Manager modules from shared sub-flake outputs
      homeManagerModules = {
        junie = junieOutputs.homeManagerModules.junie;
        cortex-code = cortexCodeOutputs.homeManagerModules.cortex-code;
        codex-acp = codexAcpOutputs.homeManagerModules.codex-acp;
        air-cli = airCliOutputs.homeManagerModules.air-cli;
      };

      # Aggregate Overlays from shared sub-flake outputs
      overlays = rec {
        junie = junieOutputs.overlays.junie;
        cortex-code = cortexCodeOutputs.overlays.cortex-code;
        codex-acp = codexAcpOutputs.overlays.codex-acp;
        air-cli = airCliOutputs.overlays.air-cli;
        default = final: prev:
          (junie final prev)
          // (cortex-code final prev)
          // (codex-acp final prev)
          // (air-cli final prev);
      };
    };
}
