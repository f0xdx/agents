# AGENTS.md - Agent Flakes Collection

This repository is a collection of Nix Flakes for various agent CLIs, associated
ACP support, and cross-harness agent tools. It follows a modular architecture
that supports both standalone usage of individual tools and aggregate management
through a root flake.

## Setup & Build Commands

### Environment

* Development Shell: Use `nix develop` in the root directory to get a shell with
  required maintenance commands (`bash`, `just`, `jq`, `curl`, `git`, `gh`,
  etc.) and development-only tools (`scc`, `shellcheck`, `shfmt`, `rumdl`,
  `nixfmt`, `statix`, `deadnix`, `nixf-diagnose`, `nixd`).
* Task Runner (Single Source of Truth): `justfile` is the leading definition for
  all project tasks, and Nix flake outputs follow it (`nix run .#update-*`,
  `nix run .#ci-update-flakes`, `nix fmt`, and root `nix flake check` checks all
  delegate to `just` recipes so local and CI workflows cannot diverge). Run
  `just` (or `just --list`) inside `nix develop` to inspect all update, format,
  lint, check, build, and repo-info targets.
* Nix Version: Requires a host Nix installation with `flakes` and `nix-command`
  experimental features enabled. `nix` itself is intentionally inherited from
  the host environment rather than bundled in `devShells.default` or update apps
  so it stays aligned with the host's Nix distribution (e.g., Determinate Nix,
  upstream Nix, or Lix) and `/etc/nix/nix.conf`.
* Tooling Consistency: Always use maintenance and development tools provided by
  the root `flake.nix` dev shell (`packages`), rather than global or system-wide
  versions (with `nix` itself intentionally inherited from the host). Keep
  runtime and development tooling cleanly separated in the root `flake.nix`:
  * Add tools required at runtime by update/CI apps or their `just` recipes
    (such as `bash`, `just`, `jq`, `curl`, `git`, `gh`) to `updateRuntimeInputs`
    (shared by `mkUpdateApp` and `devShells.default`).
  * Add tools used only for local development, formatting, linting, or analysis
    (such as `scc`, `shellcheck`, `shfmt`, `rumdl`, `nixfmt`, `statix`,
    `deadnix`, `nixf-diagnose`, and `nixd`) to `devTools` so they are bundled
    only in `devShells.default` and stay out of update/CI app closures.

### Building

* Build Package: `nix build .#<name>` from the root or
  `nix build .#<name> --flake pkgs/<category>/<name>` from anywhere.
* Pure Evaluation: Root builds should be pure. To support pure evaluation of
  unfree packages (e.g., Junie, Cortex Code, Air CLI), we use
  `allowUnfreePredicate` in the flake outputs. This allows users to build and
  run these specific packages without requiring `--impure` or global
  `allowUnfree` settings.
* Explicit Consent: By using these flakes, users acknowledge the unfree licenses
  of the included packages. The `allowUnfreePredicate` is scoped specifically to
  the packages managed by this repository; this MUST be communicated clearly
  both in the `README.md` (tabular overview with link to original license) and
  in the package-specific `pkgs/<category>/<name>/README.md` in the sub-flake
  directory.

## Testing & Validation

* Binary Check: After building, verify the binary runs:
  `./result/bin/<binary-name> --help`.
* Warning Hygiene: Always investigate and fix warnings during evaluation and
  building (e.g., deprecated `pkgs.system` vs `pkgs.stdenv.hostPlatform.system`,
  or deprecated CLI flags). Ensure local flake settings do not trigger
  unnecessary warnings.
* Wrapper Verification: Ensure required environment variables (e.g., data
  directories or runner paths) are correctly set by wrappers.
* Flake Check: Run `just check` (or `nix flake check` in the root and in
  `pkgs/<category>/<name>/`) to ensure structural integrity. In the root flake,
  `nix flake check` delegates directly to `just` recipes for RFC 166 formatting
  (`fmt-check-nix`), Nix anti-patterns (`lint-nix-statix`), dead code
  (`lint-nix-deadnix`), semantic diagnostics (`lint-nix-diagnose`), shell
  formatting (`fmt-check-shell`), Bash linting (`lint-shell`), Markdown
  formatting (`fmt-check-md`), Markdown linting (`lint-md`), and `justfile`
  formatting (`fmt-check-just`).
* Formatting: Run `just fmt` (or `nix fmt`, which delegates directly to
  `just fmt` running `fmt-nix`, `fmt-shell` using `.editorconfig`, `fmt-md`
  using `.rumdl.toml`, and `fmt-just`) whenever adding or modifying `.nix`,
  `.sh`, `.md`, or `justfile` files.
* Linting: Run `just lint` inside `nix develop` to lint all Nix, Bash, and
  Markdown files (`statix`, `deadnix`, `nixf-diagnose`, `bash -n`, `shellcheck`
  against `.shellcheckrc`, and `rumdl check` against `.rumdl.toml`), or
  `just verify` to run the full local quality gate.

## Code Style & Architecture Conventions

### Markdown Format (`rumdl`)

All Markdown files in this repository MUST be formatted and linted with `rumdl`
using the root `.rumdl.toml` (via `just fmt`, `just lint`, and
`nix flake check`):

* Line Length & Wrapping: Wrap prose at 80 characters (`MD013` with
  `reflow = true` and `reflow-mode = "normalize"`, exempting fenced code blocks
  and tables).
* Unordered Lists: Use `*` for unordered list items (`MD004`) with 2-space
  nested indentation (`MD007`).
* Clean Structure: Avoid bold face as the leading element in bullet point lists
  (use sub-headings instead); use ATX headings (`#`), `---` horizontal rules,
  fenced backtick code blocks surrounded by blank lines, and compact GFM tables.

### Nix Code Style & Conventions (RFC 166 & Nixpkgs Best Practices)

All `.nix` files in this repository MUST adhere to RFC 166 formatting and pass
all root `nix flake check` validations (`nixfmt --check`, `statix check` using
root `statix.toml`, `deadnix --fail --warn-used-underscore`, and
`nixf-diagnose`). Avoid adding global entries to `disabled` in `statix.toml`
without a documented rationale.

#### Formatting & Tooling

* Official Formatter: Format all Nix code with `just fmt` (or `nix fmt`, which
  delegates to `just fmt` via `formatter.<system>`), adhering strictly to RFC
  166.
* Editor LSP: `nixd` is provided in `devTools` for flake- and module-aware
  completions and diagnostics aligned with `nixf-diagnose`.
* Static Analysis: Keep all `.nix` files clean under `statix check .`,
  `deadnix --fail --warn-used-underscore .`, and `nixf-diagnose`.

#### Language & Idiom Hygiene

* Avoid `with`: Do not use `with` blocks (including `meta = with pkgs.lib;`).
  Use explicit attribute paths (`pkgs.lib.licenses.*`, `pkgs.jq`) or `inherit`
  so scopes remain statically clear.
* Avoid `rec`: Do not use `rec { ... }` attribute sets. Use `let ... in`
  bindings for general attribute sets, and
  `stdenv.mkDerivation (finalAttrs: { ... })` when derivation attributes
  reference one another.
* Prefer `inherit`: Use `inherit x;` and `inherit (attrset) a b;` over manual
  assignments (`x = x;`, `version = metadata.version;`).
* Unused Arguments: Prefix intentionally unused lambda arguments with `_` (e.g.,
  `final: _prev:` in overlays) and remove unused attrset pattern inputs.
* Attribute Paths & Platform: Avoid redundant quotes around attribute path
  interpolations (`metadata.systems.${system}` rather than
  `metadata.systems."${system}"`), and always use
  `pkgs.stdenv.hostPlatform.system` instead of deprecated `pkgs.system`.
* Binaries & Metadata: Always declare `meta.mainProgram` on package derivations
  and prefer `pkgs.lib.getExe` / `pkgs.lib.getExe'` over hardcoded
  `"${pkg}/bin/..."` paths where applicable.

#### Home Manager Modules & Overlays

* Module Structure: Use the standard `{ config, lib, pkgs, ... }:` signature
  with `let cfg = config.programs.<name>;` binding `options` and
  `config = lib.mkIf cfg.enable { ... };`.
* Option Definitions: Use `lib.mkEnableOption` and `lib.mkOption` with explicit
  `type` and `description`, marking read-only contract outputs (`acp.command`,
  `acp.args`, `acp.env`, bridge `package`/`command`) with `readOnly = true`.
* Inline Shell Wrappers: Prefer `pkgs.writeShellApplication` for inline shell
  wrappers so strict mode (`set -euo pipefail`) and build-time `shellcheck`
  validation are applied automatically.
* Overlay Composition: Compose aggregate overlays with
  `nixpkgs.lib.composeManyExtensions`.

### Shell Scripts (Google Shell Style Guide)

All shell scripts in this repository MUST adhere to the
[Google Shell Style Guide](https://google.github.io/styleguide/shellguide.html),
be formatted with `shfmt` using the root `.editorconfig` (Google style:
`indent_size = 2`, `binary_next_line = true`, `case_indent = true`,
`simplify = false` so `${var}` braces are preserved), and pass `shellcheck`
using the root `.shellcheckrc` inside `nix develop` (and `nix flake check`).
Avoid adding global `disable=` entries to `.shellcheckrc`; when an individual
line requires a justified exception, use a narrowly scoped inline
`# shellcheck disable=SCxxxx` directive with a brief comment explaining why.

#### Shell Choice, Scope & Portability

* Bash Only: Write executable scripts in Bash. Keep scripts concise and linear
  (if a script grows well past ~100 lines or needs complex data structures,
  prefer a structured language such as Python or Go).
* Shebang & Strict Mode: For NixOS and macOS portability, use
  `#!/usr/bin/env bash` with no flags on the shebang line, and set options
  explicitly via `set -euo pipefail`.
* Files & Sourcing: Keep update scripts under `scripts/update_<name>.sh` (for
  repository convention); sourced libraries must use `.sh`, must not be
  executable, and must be loaded with `source` rather than `.`.

#### Error Handling & Return Values

* Explicit Return Checks: Always check return values (`if ! cmd; then ...`),
  save `PIPESTATUS` immediately when inspecting pipeline stages, and avoid
  masking exit codes inside command substitutions or `local` declarations
  (declare `local var` before `var="$(cmd)"`).
* STDERR for Errors: Send all error messages to STDERR (`>&2`), ideally via a
  dedicated `err()` helper, reserving STDOUT for operational output and data.
* `set -e` Pitfalls: Watch for silent `set -e` suppression inside functions
  called in conditionals/lists (`func && ...`) and arithmetic expressions that
  evaluate to `0` (e.g., `(( i++ ))`).

#### Quoting, Expansion & Builtins

* Always Quote: Double-quote variable expansions, command substitutions, and
  strings with spaces or metacharacters (`"${var}"`, `"$(cmd)"`, `"$@"`). Use
  Bash arrays (`"${args[@]}"`) for argument lists rather than word splitting.
* Variable Braces: Prefer brace-delimited variables (`"${var}"`), while leaving
  single-character shell specials and positional parameters (`$1`, `$?`, `$@`,
  `$#`) unbraced unless needed for disambiguation (`${10}`, `${1}0`).
* Conditionals & Substitutions: Prefer `[[ ... ]]` over `[ ... ]` or `test`, use
  explicit `-n` / `-z` string tests and direct operators (`-ne`, `!=`), use
  `$(command)` instead of backticks, and use `(( ... ))` / `$(( ... ))` instead
  of `let`, `$[ ... ]`, or `expr`.
* Builtins & Safe Patterns: Prefer shell builtins and parameter expansion
  (`command -v`, `${var//a/b}`) over external tools (`which`, `sed`, useless
  `cat`). Avoid piping into `while` (use process substitution `done < <(cmd)` or
  `readarray`/`mapfile`). Guard filename wildcards with `./*`. Never use `eval`,
  aliases in scripts, or SUID/SGID permissions.

#### Structure, Naming & Formatting

* Formatting: Indent with 2 spaces (no tabs), place `; then` and `; do` on the
  same line as `if`/`for`/`while`, split long pipelines with leading `|`
  indented by 2 spaces, and include a default `*)` branch in `case` statements.
* Naming & Scope: Use `lower_snake_case` for functions and variables, always
  declare function-local and loop variables with `local`, and use
  `UPPER_SNAKE_CASE` with `readonly` for constants and exported environment
  variables.
* Organization & Comments: Include a file header comment describing purpose and
  usage; document non-trivial and library functions (globals, arguments,
  outputs, return values); place helper functions above a bottom-most `main()`
  invoked via `main "$@"` in multi-function scripts.

### Repository Structure

* Root: Management aggregate and repository-wide tools.
* `pkgs/agents/<agent-name>/`: Self-contained directory for repository-managed
  agent flakes (e.g., `pkgs/agents/junie/`, `pkgs/agents/cortex-code/`).
* `pkgs/acp/<agent-name>-acp/`: Self-contained directory for standalone ACP
  companion bridge flakes (e.g., `pkgs/acp/codex-acp/`).
* `pkgs/tools/<tool-name>/`: Self-contained directory for standalone
  cross-harness agent tools, gateways, and harness bridges (e.g.,
  `pkgs/tools/air-cli/`).
* `scripts/`: Automation scripts for metadata updates and CI triage.

### Architectural Principles & Models

This repository follows four core architectural principles:

* Upstream Respect & Minimal Duplication: We do not re-package agent CLIs that
  are already provided by upstream Home Manager. If an upstream agent also
  natively supports ACP (e.g., OpenCode via `opencode acp`, or Google
  Antigravity CLI via `agy acp`), no package or flake is maintained here.
* Gap Fulfillment: We only introduce flakes where upstream Home Manager has a
  functional gap: packaging the agent CLI itself when absent upstream
  (Integrated Agent Flake), packaging the external ACP companion bridge when the
  upstream agent lacks native ACP support (Standalone ACP Bridge Flake), or
  packaging standalone cross-harness agent tools/bridges not available upstream
  (Standalone Agent Tool Flake).
* Uniform ACP Client Contract: Regardless of whether ACP is implemented natively
  or through an external bridge, companion Home Manager modules expose a uniform
  read-only interface (`command`, `args`, `env`) so editor integrations (e.g.,
  Zed, Emacs, Neovim) can consume any agent's ACP server seamlessly.
* Pure Evaluation: Derivations must never perform network operations at build
  time. Prebuilt binaries and npm/PyPI distribution packages must be locked with
  fixed-output hashes in `metadata.json`.

#### Pattern 1: Integrated Agent Flakes (`pkgs/agents/<agent-name>/`)

Used for agents whose CLI is not packaged in the upstream Home Manager
distribution (e.g., Junie, Cortex Code). The sub-flake encapsulates both the
agent CLI and declarative ACP enablement:

* `package.nix`: Core agent CLI derivation using `pkgs.stdenv.mkDerivation`
  (assume upstream binaries are statically linked or self-contained unless a
  specific agent requires dynamic linking).
* `acp.nix`: Optional internal derivation for agents requiring an external ACP
  bridge executable according to the ACP Registry. Not exposed as a standalone
  flake package output; consumed internally by `module.nix` when
  `programs.<agent>.acp.enable = true`.
* `module.nix`: Home Manager module definition exposing a uniform interface
  across repository-managed agents:
  * `enable`: Installs the agent CLI package.
  * `package`: The agent CLI derivation.
  * `settings`: Declarative configuration (`pkgs.formats.json` or `toml`),
    materialized via `home.file` when `settings != {}`.
  * `acp.enable`: Enables ACP support. Installs the internal `acp.nix` companion
    package into `home.packages` if `metadata.acp.mode == "external"`, or acts
    as a package no-op if `metadata.acp.mode == "internal"`.
  * `acp.command`, `acp.args`, `acp.env`: Read-only options resolved from the
    installed package and `metadata.acp`, allowing downstream Home Manager
    configurations (e.g., Zed, Emacs, Neovim) to wire up the agent's ACP server
    seamlessly regardless of whether ACP is native or bridged.
* `outputs.nix`: Shared `utils.lib.eachSystem` logic (iterating over
  `builtins.attrNames metadata.systems`) exposing `packages.<agent>`,
  `packages.default`, `homeManagerModules.<agent>`,
  `homeManagerModules.default`, `overlays.<agent>`, and `overlays.default`.
* `metadata.json`: Version, binary info (URLs/Hashes), and internal/external ACP
  configuration.

#### Pattern 2: Standalone ACP Bridge Flakes (`pkgs/acp/<agent-name>-acp/`)

Used for agents that already have a dedicated CLI package and module in upstream
Home Manager, but require a companion ACP bridge according to the ACP Registry
(e.g., Codex):

* Upstream Native ACP Exemption: If an agent already has an upstream Home
  Manager module and natively implements ACP (e.g., OpenCode via `opencode acp`,
  or Google Antigravity CLI via `agy acp`), no package or sub-flake is created
  in this repository.
* `package.nix`: Core ACP bridge derivation unpacking prebuilt binaries or
  building a wrapper from locked npm/PyPI tarballs.
* `module.nix`: Home Manager companion module extending or complementing the
  agent's configuration:
  * `programs.<agent>.acp.enable` (and `programs.<agent>-acp.enable` alias):
    Adds the bridge package to `home.packages`.
  * `programs.<agent>.acp.package`: The ACP bridge package derivation.
  * `programs.<agent>.acp.command`, `programs.<agent>.acp.args`,
    `programs.<agent>.acp.env`: Read-only options pointing to the bridge
    executable, arguments, and environment variables for downstream editor
    consumption.
* `outputs.nix`: Shared `utils.lib.eachSystem` logic exposing
  `packages.<agent>-acp`, `packages.default`, `homeManagerModules.<agent>-acp`,
  `homeManagerModules.default`, `overlays.<agent>-acp`, and `overlays.default`.
* `metadata.json`: ACP bridge version, registry ID, distribution type, download
  URLs/hashes, executable command, arguments, and environment variables.

#### Pattern 3: Standalone Agent Tools & Harness Bridges (`pkgs/tools/<tool-name>/`)

Used for standalone cross-harness agent tools, proxies, or harness bridges
(e.g., JetBrains Air CLI in `pkgs/tools/air-cli/`) that route, authenticate, or
bridge multiple agent harnesses rather than acting as an agent or ACP server
themselves:

* `package.nix`: Core tool derivation unpacking platform binaries, installing
  shell completions where supported, and avoiding overlay collisions with
  upstream `nixpkgs` packages (e.g., attribute `air-cli` providing binary `air`,
  without exporting `pkgs.air`).
* `module.nix`: Home Manager module exposing `programs.<tool-name>` (`enable`,
  `package`, `settings`, and where applicable `bridges.<agent>`):
  * Mutable Configuration Merging: When a tool stores runtime secrets or session
    state in the same configuration file as user settings (e.g., `air` writing
    `proxy_secret` and `ai_access` to `~/.jetbrains-central/config.json`), use a
    `home.activation` script with `jq` to merge `settings` in-place rather than
    replacing the file with a read-only `home.file` store symlink. Where
    applicable, pin self-update channels (e.g.,
    `release_track = cfg.package.version`) by default so updates remain managed
    by Nix.
  * Declarative Harness Bridge Wrappers: When a tool bridges multiple coding
    agent harnesses (e.g., `programs.air-cli.bridges.<agent>` wrapping
    `air agents run <agent>`), provide collision-free prefixed wrapper commands
    by default (`air-<agent>`) with customizable `commandName`, optional
    `targetPackage` / `extraArgs`, and read-only `package` and `command` outputs
    so bridged invocations work cleanly alongside read-only Home Manager agent
    configurations.
* `outputs.nix`: Shared `utils.lib.eachSystem` logic exposing
  `packages.<tool-name>`, `packages.default`, `homeManagerModules.<tool-name>`,
  `homeManagerModules.default`, `overlays.<tool-name>`, and `overlays.default`.
* `metadata.json`: Tool version and platform binary URLs/hashes (no `acp`
  block).

### Metadata & ACP Support

* Metadata Format: Always use `metadata.json` for binary and ACP info. Nix
  imports this via `builtins.fromJSON (builtins.readFile ./metadata.json)`.

* ACP Registry Source: Use the official
  [ACP Registry](https://github.com/agentclientprotocol/registry) (and its live
  index at
  `https://cdn.agentclientprotocol.com/registry/v1/latest/registry.json`) as the
  single source of truth for ACP support.

* Pattern 1 Schema (Integrated Agent):

  ```json
  {
    "version": "1.2.3",
    "systems": {
      "x86_64-linux": { "url": "...", "sha256": "..." },
      "aarch64-linux": { "url": "...", "sha256": "..." },
      "aarch64-darwin": { "url": "...", "sha256": "..." }
    },
    "acp": {
      "registryId": "<registry-id>",
      "mode": "internal",
      "command": "<binary-name>",
      "args": ["--acp"],
      "env": {}
    }
  }
  ```

  When `acp.mode` is `"external"`, include `version`, `distribution` (`binary`,
  `npx`, or `uvx`), and fixed-output `systems` (or tarball/wheel URL + `sha256`)
  inside the `acp` object.

* Pattern 2 Schema (Standalone ACP Bridge):

  ```json
  {
    "version": "1.4.1",
    "registryId": "<agent-name>-acp",
    "distribution": "binary",
    "systems": {
      "x86_64-linux": { "url": "...", "sha256": "..." },
      "aarch64-linux": { "url": "...", "sha256": "..." },
      "aarch64-darwin": { "url": "...", "sha256": "..." }
    },
    "command": "<bridge-binary-name>",
    "args": [],
    "env": {}
  }
  ```

  For npm/PyPI bridges, specify `tarball` (or `wheel`) and `sha256` under
  `distribution` instead of platform-specific archives.

* Pattern 3 Schema (Standalone Agent Tool / Harness Bridge):

  ```json
  {
    "version": "3.2.0",
    "systems": {
      "x86_64-linux": { "url": "...", "sha256": "..." },
      "aarch64-linux": { "url": "...", "sha256": "..." },
      "aarch64-darwin": { "url": "...", "sha256": "..." }
    }
  }
  ```

* Code Reuse: Root `flake.nix` and sub-flakes both import and call shared
  `outputs.nix` files.

## Adding a New Agent, ACP Bridge, or Tool

To add agent tooling to this collection, follow this decision tree:

### 1. Upstream & Registry Check

* Determine Tool Category: Check whether the tool is an agent CLI, an ACP
  bridge, or a standalone cross-harness tool/bridge.
* Check Upstream Home Manager: Determine whether the tool or agent CLI is
  already packaged and maintained in the upstream Home Manager distribution.
* Check ACP Registry: For agents, inspect
  `https://github.com/agentclientprotocol/registry` (`registry.json`) to
  determine whether ACP is native or bridged.
  * If agent is in upstream Home Manager and supports ACP natively (e.g.,
    OpenCode): Do not create a flake. Upstream Home Manager satisfies all
    requirements.
  * If agent is in upstream Home Manager and requires an external bridge: Create
    a Standalone ACP Bridge Flake (`pkgs/acp/<name>-acp/`) using Pattern 2.
  * If agent is not in upstream Home Manager: Create an Integrated Agent Flake
    (`pkgs/agents/<name>/`) using Pattern 1.
  * If tool is a standalone cross-harness agent bridge, gateway, or utility not
    in upstream Home Manager (e.g., Air CLI): Create a Standalone Agent Tool
    Flake (`pkgs/tools/<name>/`) using Pattern 3.

### 2. Implement Sub-Flake

* Create Directory: `mkdir -p pkgs/<category>/<name>` (`agents`, `acp`, or
  `tools`)
* Initialize Metadata: Create `metadata.json` matching Pattern 1, Pattern 2, or
  Pattern 3 schema.
* Implement Derivations: Create `package.nix` (and internal `acp.nix` if Pattern
  1 with external ACP). Ensure derivations use
  `pkgs.stdenv.hostPlatform.system`.
* Implement Module: Create `module.nix` providing either `programs.<name>`
  (Pattern 1 / Pattern 3) or `programs.<name>.acp` / `programs.<name>-acp`
  (Pattern 2).
* Define Outputs: Create `outputs.nix` exposing `packages`, `devShells`,
  `homeManagerModules`, and `overlays`.
* Create Sub-Flake: Create `flake.nix` importing `outputs.nix`.

### 3. Register in Root Flake & Documentation

* Root Flake Registration: Import `outputs.nix` in root `flake.nix`, register
  packages, Home Manager modules, overlays, and add any unfree package names to
  `allowUnfreePredicate`.
* Create Update Script: Add `scripts/update_<name>.sh` (or
  `scripts/update_<name>_acp.sh`) using `jq` and fixed-output hashes.
* Register Justfile, Root Flake App & CI Entry: Wire the new sub-flake into
  `justfile` first (`flake_dirs`, `update`, `update-<name>`, and `build`),
  expose its delegating app in root `flake.nix` using `mkUpdateApp`, and
  register `<name>:pkgs/<category>/<name>:scripts/update_<name>.sh` in `FLAKES`
  inside `scripts/ci_update_and_triage.sh`.
* Update Skill & Documentation: Update the reference table in
  `.agents/skills/update-agent-flake/SKILL.md` and the status table in
  `README.md`.

## Maintenance & Updates

### Automated Updates

* Update Task: Run `just update` (all flakes) or `just update <name>` /
  `nix run .#update-<name>` to fetch the latest version info and update locks.
* Script Convention: Update scripts should be placed in `scripts/`, adhere to
  the Google Shell Style Guide (passing `shellcheck` with root `.shellcheckrc`),
  use `jq` for robust JSON handling, and update both sub-flake and root flake
  locks.
* Skill Maintenance: Maintain the unified `.agents/skills/update-agent-flake`
  skill when adding or updating flakes in this collection.

## Commit Guidelines

* Format: Use Conventional Commits.
* Examples:
  * `feat(junie): add aarch64-darwin support`
  * `chore(junie): update to version 888.195`
  * `refactor(air-cli): migrate from air-gateway and categorize pkgs`

## Security Considerations

* Credentials: Never include API keys or credentials in the repository.
* Unfree Software: Clearly mark unfree licenses in the `meta` section of
  derivations.
* Purity: Always use fixed-output hashes (`sha256`) for downloads. Never perform
  network operations inside a derivation's build phase.
