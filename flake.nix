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
          pkgs.bash
          pkgs.just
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
          pkgs.rumdl
          pkgs.nixfmt
          pkgs.statix
          pkgs.deadnix
          pkgs.nixf-diagnose
          pkgs.nixd
        ];

        mkJustCheck =
          name: recipe: nativeBuildInputs:
          pkgs.runCommandLocal "check-${name}"
            {
              nativeBuildInputs = [ pkgs.just ] ++ nativeBuildInputs;
            }
            ''
              just --justfile ${self}/justfile --working-directory ${self} ${recipe}
              touch "$out"
            '';

        mkUpdateApp = name: description: justRecipe: {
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
                exec just ${justRecipe} "$@"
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

        # Unified formatter (`nix fmt`) delegating to `just fmt` as single source of truth
        formatter = pkgs.writeShellApplication {
          name = "fmt";
          runtimeInputs = [
            pkgs.bash
            pkgs.just
            pkgs.nixfmt
            pkgs.shfmt
            pkgs.rumdl
            pkgs.findutils
          ];
          text = ''
            exec just fmt "$@"
          '';
        };

        # Pure formatting and static-analysis checks delegating to `just` recipes
        checks = {
          nix-format = mkJustCheck "nix-format" "fmt-check-nix" [ pkgs.nixfmt ];
          nix-statix = mkJustCheck "nix-statix" "lint-nix-statix" [ pkgs.statix ];
          nix-deadnix = mkJustCheck "nix-deadnix" "lint-nix-deadnix" [ pkgs.deadnix ];
          nix-diagnose = mkJustCheck "nix-diagnose" "lint-nix-diagnose" [ pkgs.nixf-diagnose ];
          shell-format = mkJustCheck "shell-format" "fmt-check-shell" [ pkgs.shfmt ];
          shellcheck = mkJustCheck "shellcheck" "lint-shell" [ pkgs.shellcheck ];
          markdown-format = mkJustCheck "markdown-format" "fmt-check-md" [ pkgs.rumdl ];
          markdown-lint = mkJustCheck "markdown-lint" "lint-md" [ pkgs.rumdl ];
          justfile-format = mkJustCheck "justfile-format" "fmt-check-just" [ ];
        };

        # Aggregated devShell with repository management and development tools
        devShells.default = pkgs.mkShell {
          name = "flakes-management-shell";
          packages = updateRuntimeInputs ++ devTools;

          shellHook = ''
            echo "Nix Flakes Management Shell"
            echo "Task runner: run 'just' (or 'just --list') to see all update, format, lint, check, and build targets"
            echo "Dev tools: just, scc, shellcheck, shfmt, rumdl, nixfmt, statix, deadnix, nixf-diagnose, nixd"
          '';
        };

        # Apps for management tasks (all delegating to `just` recipes)
        apps = {
          update-flakes = mkUpdateApp "update-flakes" "Update all agent flakes and lockfiles" "update";
          ci-update-flakes =
            mkUpdateApp "ci-update-flakes"
              "Run isolated per-flake updates, build verification, and AI failure triage"
              "ci-update";
          update-junie =
            mkUpdateApp "update-junie" "Update the Junie agent flake metadata and locks"
              "update-junie";
          update-cortex-code =
            mkUpdateApp "update-cortex-code" "Update the Cortex Code agent flake metadata and locks"
              "update-cortex-code";
          update-codex-acp =
            mkUpdateApp "update-codex-acp" "Update the OpenAI Codex ACP flake metadata and locks"
              "update-codex-acp";
          update-air-cli =
            mkUpdateApp "update-air-cli" "Update the JetBrains Air CLI flake metadata and locks"
              "update-air-cli";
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
