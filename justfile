# Agent Flakes Collection — Task Runner (Single Source of Truth)
# Flake apps (`nix run .#*`), `nix fmt`, and `nix flake check` all delegate to recipes here.
# Run `just` (or `just --list`) inside `nix develop` to view available targets.

set shell := ["bash", "-euo", "pipefail", "-c"]

flake_dirs := "pkgs/agents/junie pkgs/agents/cortex-code pkgs/acp/codex-acp pkgs/tools/air-cli"

# Show all available tasks grouped by category
[private]
default:
    @just --list --unsorted

# ---------------------------------------------------------------------------
# Updates
# ---------------------------------------------------------------------------

# Update all flakes and locks (default), or a single flake (junie, cortex-code, codex-acp, air-cli)
[group('update')]
update target="all":
    @case "{{ target }}" in \
      all) \
        echo "Updating all flakes..."; \
        SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_junie.sh; \
        SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_cortex_code.sh; \
        SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_codex_acp.sh; \
        SKIP_ROOT_LOCK_UPDATE=1 bash scripts/update_air_cli.sh; \
        echo "Updating root flake lock..."; \
        nix flake update; \
        echo "All flakes updated."; \
        ;; \
      junie) \
        exec bash scripts/update_junie.sh; \
        ;; \
      cortex-code) \
        exec bash scripts/update_cortex_code.sh; \
        ;; \
      codex-acp) \
        exec bash scripts/update_codex_acp.sh; \
        ;; \
      air-cli) \
        exec bash scripts/update_air_cli.sh; \
        ;; \
      *) \
        echo "Error: unknown update target '{{ target }}'" >&2; \
        echo "Valid targets: all, junie, cortex-code, codex-acp, air-cli" >&2; \
        exit 1; \
        ;; \
    esac

# Update the Junie agent flake metadata and locks
[group('update')]
update-junie:
    @just update junie

# Update the Cortex Code agent flake metadata and locks
[group('update')]
update-cortex-code:
    @just update cortex-code

# Update the OpenAI Codex ACP bridge flake metadata and locks
[group('update')]
update-codex-acp:
    @just update codex-acp

# Update the JetBrains Air CLI flake metadata and locks
[group('update')]
update-air-cli:
    @just update air-cli

# Refresh the root flake.lock without running upstream metadata scripts
[group('update')]
update-lock:
    nix flake update

# Run the isolated CI update & triage workflow (pass extra flags, e.g. `just ci-update --dry-run`)
[group('update')]
[positional-arguments]
ci-update *args:
    @exec bash scripts/ci_update_and_triage.sh "$@"

# Run the CI update & triage workflow locally in --dry-run mode
[group('update')]
ci-dry-run:
    @just ci-update --dry-run

# ---------------------------------------------------------------------------
# Formatting
# ---------------------------------------------------------------------------

# Format all Nix (RFC 166), Bash (Google style), Markdown (rumdl), and justfile files
[group('format')]
fmt: fmt-nix fmt-shell fmt-md fmt-just

# Verify formatting of all Nix, Bash, Markdown, and justfile files without modifying them
[group('format')]
fmt-check: fmt-check-nix fmt-check-shell fmt-check-md fmt-check-just

# Format all Nix files with nixfmt (RFC 166)
[group('format')]
fmt-nix:
    find . -name '*.nix' -not -path './.git/*' -not -path './.direnv/*' -exec nixfmt {} +

# Verify all Nix files conform to RFC 166 formatting
[group('format')]
fmt-check-nix:
    find . -name '*.nix' -not -path './.git/*' -not -path './.direnv/*' -exec nixfmt --check {} +

# Format all Bash scripts under scripts/ with shfmt (using .editorconfig)
[group('format')]
fmt-shell:
    shfmt -w scripts

# Verify all Bash scripts under scripts/ conform to .editorconfig formatting
[group('format')]
fmt-check-shell:
    shfmt -d scripts

# Format all Markdown files with rumdl (80-char word-wrap and asterisk lists via .rumdl.toml)
[group('format')]
fmt-md:
    rumdl fmt .

# Verify all Markdown files conform to .rumdl.toml formatting
[group('format')]
fmt-check-md:
    rumdl fmt --check .

# Format the root justfile
[group('format')]
fmt-just:
    just --fmt --unstable

# Verify the root justfile formatting
[group('format')]
fmt-check-just:
    just --fmt --check --unstable

# ---------------------------------------------------------------------------
# Linting & Static Analysis
# ---------------------------------------------------------------------------

# Run all linters across Nix, Bash, and Markdown files
[group('lint')]
lint: lint-nix lint-shell lint-md

# Run all Nix static analyzers (statix, deadnix, nixf-diagnose)
[group('lint')]
lint-nix: lint-nix-statix lint-nix-deadnix lint-nix-diagnose

# Lint Nix files for anti-patterns with statix
[group('lint')]
lint-nix-statix:
    statix check .

# Check Nix files for dead code with deadnix
[group('lint')]
lint-nix-deadnix:
    deadnix --fail --warn-used-underscore .

# Run semantic Nix diagnostics with nixf-diagnose
[group('lint')]
lint-nix-diagnose:
    find . -name '*.nix' -not -path './.git/*' -not -path './.direnv/*' -exec nixf-diagnose {} +

# Auto-fix safe Nix lint findings (statix fix and deadnix --edit)
[group('lint')]
lint-nix-fix:
    statix fix .
    deadnix --edit .

# Lint and syntax-check all Bash scripts (shellcheck and bash -n)
[group('lint')]
lint-shell:
    for script in scripts/*.sh scripts/lib/*.sh; do bash -n "${script}"; done
    shellcheck scripts/*.sh scripts/lib/*.sh

# Lint all Markdown files with rumdl (using .rumdl.toml)
[group('lint')]
lint-md:
    rumdl check --deny-config-warnings .

# ---------------------------------------------------------------------------
# Checks & Builds
# ---------------------------------------------------------------------------

# Run nix flake check on the root flake and all sub-flakes
[group('check')]
check: check-root check-subflakes

# Run nix flake check on the root flake (schema + all pure format/lint checks)
[group('check')]
check-root:
    nix flake check

# Run nix flake check on every sub-flake in isolation
[group('check')]
check-subflakes:
    for dir in {{ flake_dirs }}; do echo "Checking ./${dir}..."; nix flake check "./${dir}"; done

# Build all packages (default) or a single package (junie, cortex-code, codex-acp, air-cli)
[group('check')]
build target="all":
    @case "{{ target }}" in \
      all) \
        nix build --no-link .#junie .#cortex-code .#codex-acp .#air-cli; \
        ;; \
      junie | cortex-code | codex-acp | air-cli) \
        nix build --no-link ".#{{ target }}"; \
        ;; \
      *) \
        echo "Error: unknown build target '{{ target }}'" >&2; \
        echo "Valid targets: all, junie, cortex-code, codex-acp, air-cli" >&2; \
        exit 1; \
        ;; \
    esac

# Run the full local quality gate (format check, lint, flake checks, and builds)
[group('check')]
verify: fmt-check lint check build

# ---------------------------------------------------------------------------
# Repository Info
# ---------------------------------------------------------------------------

# Display current locked versions from every sub-flake metadata.json
[group('info')]
versions:
    for dir in {{ flake_dirs }}; do name="${dir##*/}"; ver="$(jq -r '.version' "${dir}/metadata.json")"; printf '%-14s %s\n' "${name}" "${ver}"; done

# Display repository code and language statistics with scc
[group('info')]
stats:
    scc --exclude-dir .git,.direnv .
