---
name: update-agent-flake
description: >-
  Expert procedural guidance for updating agent CLI flakes (e.g., Junie, Cortex Code, or all agents)
  in this repository. Use when asked to update agent metadata, refresh flake locks, verify builds,
  inspect upstream release sources, or maintain the agent flake collection.
---

# Update Agent Flake Skill

Procedural guidance for updating agent flakes, generating `metadata.json`,
refreshing flake locks, and verifying builds.

## Workflow

### 1. Identify Target Package

Determine whether the update is for a specific package (`junie`, `cortex-code`,
`codex-acp`, `air-cli`, etc.) or for all flakes in the repository.

### 2. Optional: Verify Upstream Release Source & ACP Registry

Before running the update script, optionally check if upstream source
mechanisms, endpoints, or ACP Registry definitions
(`https://cdn.agentclientprotocol.com/registry/v1/latest/registry.json` or
`https://github.com/agentclientprotocol/registry`) have changed:

* Junie: Check `https://junie.jetbrains.com/` and inspect
  `https://junie.jetbrains.com/install.sh`, `update-info.jsonl`, or
  `junie/agent.json` in the ACP Registry.
* Cortex Code: Check Snowflake S3 bucket prefix
  (`sfc-repo.snowflakecomputing.com/cortex-code-cli/a4643c4278/stable_version.txt`)
  and `cortex-code/agent.json` in the ACP Registry.
* Codex ACP: Check `codex-acp/agent.json` in the ACP Registry
  (`https://raw.githubusercontent.com/agentclientprotocol/registry/main/codex-acp/agent.json`)
  and npm registry
  (`https://registry.npmjs.org/@agentclientprotocol/codex-acp`).
* Air CLI: Check `https://download.jetbrains.com/air-cli/stable/install.sh` and
  `https://download.jetbrains.com/air-cli/stable/version.txt` (with per-version
  `checksums.txt` and per-archive `.sha256`).

### 3. Execute Update

Run the update command from the repository root:

* For a specific agent, ACP bridge, or tool:

  ```bash
  just update <name>        # or: nix run .#update-<name>
  # Alternatively: ./scripts/update_<name>.sh
  ```

* For all flakes:

  ```bash
  just update               # or: nix run .#update-flakes
  ```

* For isolated per-flake updates with build verification and CI failure triage:

  ```bash
  just ci-dry-run           # or: nix run .#ci-update-flakes -- --dry-run
  ```

### 4. Verify Metadata & Lockfiles

Ensure that:

* `pkgs/<category>/<name>/metadata.json` contains valid version, URLs, and
  SHA-256 hashes for all supported platforms (`x86_64-linux`, `aarch64-linux`,
  `aarch64-darwin`), as well as a valid `acp` block for Pattern 1 / Pattern 2
  flakes.
* Sub-flake lock (`pkgs/<category>/<name>/flake.lock`) and root `flake.lock` are
  updated.

### 5. Verify Builds & Binaries

Verify that the derivation builds cleanly and the binary executes:

```bash
# Build derivation
nix build .#<name>

# Verify binary help output
./result/bin/<binary-name> --help

# Format any modified Nix, Bash, Markdown, and justfile files (nixfmt + shfmt + rumdl + just --fmt)
just fmt          # or: nix fmt

# Lint all Nix, Bash, and Markdown files
just lint

# Structural, formatting, Nix lint, shfmt, shellcheck, rumdl, and justfile verification
just check        # or: nix flake check && nix flake check ./pkgs/<category>/<name>
```

### 6. Commit Changes

Commit updates using Conventional Commits:

* Single flake: `chore(<name>): update to version <VERSION>`
* Multiple/All flakes: `chore(flakes): update all agent flakes`

## Agent Reference Table

### Integrated Agent Flakes (Pattern 1: `pkgs/agents/`)

| Agent | Flake Directory | Script | Upstream Source | ACP Mode & Registry ID |
| --- | --- | --- | --- | --- |
| Junie | `pkgs/agents/junie` | `scripts/update_junie.sh` | JetBrains GitHub `update-info.jsonl` | `internal` (`junie`, `--acp=true`) |
| Cortex Code | `pkgs/agents/cortex-code` | `scripts/update_cortex_code.sh` | Snowflake S3 bucket manifest | `internal` (`cortex-code`, `acp serve`) |

### Standalone ACP Bridge Flakes (Pattern 2: `pkgs/acp/`)

| Agent Bridge | Flake Directory | Script | Upstream Source | ACP Registry ID & Type |
| --- | --- | --- | --- | --- |
| Codex ACP | `pkgs/acp/codex-acp` | `scripts/update_codex_acp.sh` | npm `@agentclientprotocol/codex-acp` | `codex-acp` (npm package) |

### Standalone Agent Tools & Harness Bridges (Pattern 3: `pkgs/tools/`)

| Tool | Flake Directory | Script | Upstream Source | Binary |
| --- | --- | --- | --- | --- |
| Air CLI | `pkgs/tools/air-cli` | `scripts/update_air_cli.sh` | `download.jetbrains.com/air-cli` (`stable/version.txt` & `checksums.txt`) | `air` |

## Adding a New Agent, ACP Bridge, or Tool to this Skill

When adding new agent tooling:

1. Verify upstream Home Manager status: check if the tool or agent CLI and
   module are already provided upstream.
2. Check `https://github.com/agentclientprotocol/registry` (`registry.json`):
   * If the agent is in upstream Home Manager and supports ACP natively (e.g.,
     OpenCode via `opencode acp`), no flake is required.
   * If the agent is in upstream Home Manager and requires an external bridge,
     add it as a Standalone ACP Bridge (`pkgs/acp/<name>-acp/`, Pattern 2).
   * If the agent is not in upstream Home Manager, add it as an Integrated Agent
     Flake (`pkgs/agents/<name>/`, Pattern 1).
   * If the tool is a standalone cross-harness bridge, gateway, or utility not
     in upstream Home Manager, add it as a Standalone Agent Tool Flake
     (`pkgs/tools/<name>/`, Pattern 3).
3. Ensure the update script (`scripts/update_<name>.sh` or
   `scripts/update_<name>_acp.sh`) follows the Google Shell Style Guide rules
   below, passes `shellcheck` against the root `.shellcheckrc` inside
   `nix develop`, is wired into root `justfile` (`flake_dirs`, `update`,
   `update-<name>`, `build`), has a delegating app in root `flake.nix` under
   `apps`, and is listed as
   `<name>:pkgs/<category>/<name>:scripts/update_<name>.sh` in `FLAKES` inside
   `scripts/ci_update_and_triage.sh`.
4. Add an entry to the Agent Reference Table above.

## Nix Code Standards (RFC 166 & Nixpkgs Best Practices)

When modifying any `.nix` file, format with `just fmt` (`nix fmt`) and verify
with `just check` (`nix flake check`, which runs `nixfmt --check`,
`statix check` against root `statix.toml`,
`deadnix --fail --warn-used-underscore`, `nixf-diagnose`, `shfmt -d scripts`,
`shellcheck`, and `justfile-format`):

* Avoid `with` and `rec`; prefer explicit `pkgs.*` / `pkgs.lib.*`, `let ... in`,
  `inherit`, and `stdenv.mkDerivation (finalAttrs: { ... })` when
  self-referencing.
* Prefix intentionally unused lambda arguments with `_` (e.g., `final: _prev:`),
  avoid redundant quotes around attribute path interpolations
  (`metadata.systems.${system}`), and always use
  `pkgs.stdenv.hostPlatform.system` and `pkgs.lib.getExe` where applicable.

## Shell Script Standards (Google Shell Style Guide)

When writing or modifying scripts under `scripts/`, adhere to the
[Google Shell Style Guide](https://google.github.io/styleguide/shellguide.html),
format with `nix fmt` (running `shfmt` using root `.editorconfig`), and verify
with `nix flake check` or
`nix develop --command shellcheck scripts/*.sh scripts/lib/*.sh` (configured via
root `.shellcheckrc`):

* Use `#!/usr/bin/env bash` (for NixOS/macOS portability, no flags on the
  shebang) with `set -euo pipefail`, and keep scripts concise and linear (~100
  lines or consider Python/Go for complex logic).
* Send all error messages to STDERR (`>&2`, e.g., via an `err()` helper), check
  return values explicitly, and declare `local` variables separately from
  command substitutions (`local val; val="$(cmd)"`) so exit codes are never
  masked.
* Always double-quote expansions (`"${var}"`, `"$(cmd)"`, `"$@"`), prefer
  brace-delimited `${var}` (leaving single-char specials/positionals like `$1`,
  `$?`, `$@` unbraced), and use arrays (`"${args[@]}"`) for flag lists.
* Prefer `[[ ... ]]` with explicit `-n` / `-z` tests over `[ ... ]` or `test`,
  `$(...)` over backticks, `(( ... ))` / `$(( ... ))` over `let`/`expr`, and
  builtins (`command -v`, `${var//a/b}`) over external tools (`which`, `sed`,
  useless `cat`).
* Avoid piping into `while` (use `done < <(cmd)` or `readarray`/`mapfile`),
  guard wildcards with `./*`, include a default `*)` branch in `case`
  statements, and never use `eval` or aliases.
* Format with 2-space indentation (no tabs), `; then` / `; do` on the same line,
  `lower_snake_case` for functions and `local` variables, `UPPER_SNAKE_CASE`
  with `readonly` for constants/env vars, header comments on files and
  non-trivial functions, and a bottom-most `main "$@"` entrypoint for
  multi-function scripts.
