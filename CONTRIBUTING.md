# Contributing to Agent Flakes

Thank you for your interest in contributing to this collection of Nix Flakes for
AI coding agents, Agent Client Protocol (ACP) bridges, and cross-harness agent
tools. This document outlines the architectural principles, maintenance
workflows, and guidelines for adding or updating packages.

## Architectural Principles

This repository follows four core principles to stay maintainable and composable
with the broader Nix ecosystem:

### Upstream Respect and Minimal Duplication

We do not re-package agent CLIs that are already maintained in upstream Home
Manager. If an upstream agent also natively supports ACP (for example, OpenCode
via `opencode acp`), no package or flake is maintained here.

### Gap Fulfillment

We only introduce flakes where upstream Home Manager has a functional gap:

* Packaging the agent CLI itself when absent upstream (Pattern 1: Integrated
  Agent Flake under `pkgs/agents/`)
* Packaging the external ACP companion bridge when an upstream agent lacks
  native ACP support (Pattern 2: Standalone ACP Bridge Flake under `pkgs/acp/`)
* Packaging standalone cross-harness agent tools, gateways, or bridges not
  available upstream (Pattern 3: Standalone Agent Tool Flake under
  `pkgs/tools/`)

### Uniform ACP Client Contract

Regardless of whether ACP is implemented natively by an agent or provided
through an external bridge, companion Home Manager modules expose a uniform
read-only interface (`programs.<agent>.acp.command`, `args`, `env`) so editor
integrations (such as Zed, Neovim, or Emacs) can wire up any agent's ACP server
seamlessly.

### Pure Evaluation

Derivations must never perform network operations at build time. All prebuilt
binaries and npm/PyPI distribution tarballs are locked with fixed-output SHA-256
hashes in each package's `metadata.json`.

---

## Development Setup

### Prerequisites

* Nix with `flakes` and `nix-command` experimental features enabled
  (`x86_64-linux`, `aarch64-linux`, or `aarch64-darwin`)

### Entering the Development Shell

Always use the tools provided by the root development shell rather than relying
on host-installed utilities (`nix` itself is intentionally inherited from the
host so it stays compatible with your Nix distribution and `/etc/nix/nix.conf`).
The dev shell includes the update/CI runtime helpers (`bash`, `just`, `jq`,
`curl`, `git`, `gh`, `gnused`, `gnugrep`, `gawk`, `findutils`) as well as
development-only tools (`scc`, `shellcheck`, `shfmt`, `rumdl`, `nixfmt`,
`statix`, `deadnix`, `nixf-diagnose`, `nixd`) that are excluded from CI and
update app closures:

```bash
nix develop
just              # List all available project tasks
```

### Building, Formatting, Linting, and Verifying

The root [`justfile`](./justfile) is the single source of truth for all project
tasks — `nix fmt`, root `nix flake check` checks, and `nix run .#update-*` /
`.#ci-update-flakes` all delegate to `just` recipes under the hood so local and
CI behavior never diverge:

```bash
just fmt          # Format all Nix, Bash, Markdown, and justfile files (also invoked by `nix fmt`)
just lint         # Lint all Nix (statix, deadnix, nixf-diagnose), Bash (shellcheck, bash -n), and Markdown (rumdl) files
just check        # Run `nix flake check` on root (all 9 just-backed checks) and every sub-flake
just build        # Build all packages (or `just build junie` for one package)
just verify       # Run the full local gate: fmt-check, lint, check, and build
just versions     # Show locked versions across all sub-flakes
just stats        # Show lines-of-code statistics via `scc`
```

You can also invoke Nix directly to build a package and run its binary or check
a single sub-flake:

```bash
nix build .#junie
./result/bin/junie --help
nix build ./pkgs/tools/air-cli
nix flake check ./pkgs/agents/junie
```

---

## Updating Packages

Each package stores its version, platform download URLs, SHA-256 hashes, and ACP
metadata in `pkgs/<category>/<name>/metadata.json`. Update scripts live in
`scripts/` and are exposed as Nix flake apps.

### Updating All Flakes

To update all sub-flakes and refresh the root `flake.lock` in one command:

```bash
just update
# or without entering `nix develop`:
nix run .#update-flakes
```

### Updating a Single Flake

To update a specific package and refresh locks:

```bash
just update junie        # or: just update-junie / nix run .#update-junie
just update cortex-code  # or: just update-cortex-code / nix run .#update-cortex-code
just update codex-acp    # or: just update-codex-acp / nix run .#update-codex-acp
just update air-cli      # or: just update-air-cli / nix run .#update-air-cli
```

### Automated Daily CI and AI Triage

A scheduled GitHub Actions workflow
([`.github/workflows/update-flakes.yml`](./.github/workflows/update-flakes.yml))
runs daily at `06:00 UTC` via `nix run .#ci-update-flakes`:

* Updates each sub-flake in isolation and verifies it with
  `nix flake check ./<flake-dir>` and `nix build .#<name>`
* Commits and pushes passing updates directly to `main`, reverting and isolating
  any failing flake so healthy packages are never blocked
* Optionally invokes an OpenAI-compatible chat completions endpoint on failure
  (when `AI_API_URL` and `AI_API_KEY` are configured) to diagnose the root cause
  from build logs and repository files, falling back cleanly to log-based
  reports otherwise
* Maintains at most one open tracking issue labeled `flake-update-failure`
  (auto-closing it once all flakes recover)
* Opens or updates a verified Draft Fix PR (`fix/flake-update-<name>`) when an
  automated fix passes `nix flake check` and `nix build`

You can test the CI orchestration locally without pushing commits or opening
GitHub issues/PRs using `--dry-run`:

```bash
just ci-dry-run
# or:
nix run .#ci-update-flakes -- --dry-run
```

---

## Adding a New Package

Before adding a new package, consult the
[ACP Registry](https://github.com/agentclientprotocol/registry)
(`https://cdn.agentclientprotocol.com/registry/v1/latest/registry.json`) and
upstream Home Manager to select the appropriate pattern:

| Scenario | Pattern | Directory |
| --- | --- | --- |
| Agent CLI is not in upstream Home Manager | Pattern 1: Integrated Agent Flake | `pkgs/agents/<agent-name>/` |
| Agent CLI is in upstream Home Manager, but requires an external ACP bridge | Pattern 2: Standalone ACP Bridge Flake | `pkgs/acp/<agent-name>-acp/` |
| Tool is a standalone cross-harness bridge, gateway, or utility | Pattern 3: Standalone Agent Tool Flake | `pkgs/tools/<tool-name>/` |

### Implementation Checklist

1. Create the sub-flake directory under `pkgs/<category>/<name>/` with:
   * `metadata.json` containing locked versions, per-system URLs/hashes
     (`x86_64-linux`, `aarch64-linux`, `aarch64-darwin`), and ACP configuration
     (if applicable)
   * `package.nix` (and optional internal `acp.nix` for Pattern 1 agents with
     external ACP bridges) using `pkgs.stdenv.hostPlatform.system`
   * `module.nix` exposing the Home Manager module options
   * `outputs.nix` exporting `packages`, `devShells`, `homeManagerModules`, and
     `overlays`
   * `flake.nix` importing `./outputs.nix`
   * `README.md` documenting standalone usage, Home Manager configuration, and
     upstream license terms
2. Register the new sub-flake in the root [`flake.nix`](./flake.nix):
   * Import `./pkgs/<category>/<name>/outputs.nix`
   * Expose its `packages`, `homeManagerModules`, and `overlays`
   * If the package is unfree, add its derivation name to `allowUnfreePredicate`
     and document the license in [`README.md`](./README.md)
3. Add an update script in `scripts/update_<name>.sh`:
   * Guard the trailing root `nix flake update` with
     `if [[ "${SKIP_ROOT_LOCK_UPDATE:-0}" != "1" ]]; then nix flake update; fi`
   * Wire it into [`justfile`](./justfile) (`flake_dirs`, `update`,
     `update-<name>`, `build`), expose its delegating `update-<name>` app in
     `flake.nix`, and include a
     `<name>:pkgs/<category>/<name>:scripts/update_<name>.sh` entry in `FLAKES`
     inside
     [`scripts/ci_update_and_triage.sh`](./scripts/ci_update_and_triage.sh)
4. Verify with `just verify` (or `nix fmt`, `nix flake check`,
   `nix flake check ./pkgs/<category>/<name>`, and `nix build .#<name>`).

---

## Code Style and Commit Conventions

### Nix and Shell Guidelines

* Format all `.nix` and `.sh` files with `nix fmt` (`nixfmt` for RFC 166 and
  `shfmt` configured via [`.editorconfig`](./.editorconfig)) and keep them
  passing `nix flake check` (`nixfmt --check`, `statix check` with root
  [`statix.toml`](./statix.toml), `deadnix --fail --warn-used-underscore`,
  `nixf-diagnose`, `shfmt -d scripts`, and `shellcheck`)
* Follow modern Nixpkgs/`nix.dev` idioms: avoid `with` and `rec`, prefer
  `inherit` and `pkgs.lib.getExe`, prefix unused overlay parameters with `_`,
  and use `pkgs.stdenv.hostPlatform.system` rather than `pkgs.system`
* Ensure evaluations and builds produce zero Nix warnings
* Follow the
  [Google Shell Style Guide](https://google.github.io/styleguide/shellguide.html)
  for all shell scripts and keep them passing `shfmt -d scripts` (against
  [`.editorconfig`](./.editorconfig)) and `shellcheck` (against
  [`.shellcheckrc`](./.shellcheckrc)) — both verified automatically during
  `nix flake check` and available locally in `nix develop`
* Never embed credentials, tokens, or network calls inside Nix build phases

### Markdown Style

* Format and lint all `.md` files with `rumdl` via `just fmt` and `just lint`
  (configured in [`.rumdl.toml`](./.rumdl.toml) and enforced by
  `nix flake check`)
* Wrap prose at 80 characters with word wrap (fenced code blocks and tables are
  exempt)
* Use `*` for unordered list items with 2-space nested indentation
* Avoid bold face as the leading element in bullet point lists; use sub-headings
  where hierarchy is needed

### Commit Messages

Follow [Conventional Commits](https://www.conventionalcommits.org/):

* `feat(junie): add aarch64-darwin support`
* `chore(cortex-code): update to version 1.2.41`
* `fix(ci): handle empty upstream hash response`
