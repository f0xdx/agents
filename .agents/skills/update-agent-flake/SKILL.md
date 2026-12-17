---
name: update-agent-flake
description: >-
  Expert procedural guidance for updating agent CLI flakes (e.g., Junie, Cortex Code, or all agents)
  in this repository. Use when asked to update agent metadata, refresh flake locks, verify builds,
  inspect upstream release sources, or maintain the agent flake collection.
---

# Update Agent Flake Skill

Procedural guidance for updating agent flakes, generating `metadata.json`, refreshing flake locks, and verifying builds.

## Workflow

### 1. Identify Target Package

Determine whether the update is for a specific package (`junie`, `cortex-code`, `codex-acp`, `air-cli`, etc.) or for all flakes in the repository.

### 2. Optional: Verify Upstream Release Source & ACP Registry

Before running the update script, optionally check if upstream source mechanisms, endpoints, or ACP Registry definitions (`https://cdn.agentclientprotocol.com/registry/v1/latest/registry.json` or `https://github.com/agentclientprotocol/registry`) have changed:
* Junie: Check `https://junie.jetbrains.com/` and inspect `https://junie.jetbrains.com/install.sh`, `update-info.jsonl`, or `junie/agent.json` in the ACP Registry.
* Cortex Code: Check Snowflake S3 bucket prefix (`sfc-repo.snowflakecomputing.com/cortex-code-cli/a4643c4278/stable_version.txt`) and `cortex-code/agent.json` in the ACP Registry.
* Codex ACP: Check `codex-acp/agent.json` in the ACP Registry (`https://raw.githubusercontent.com/agentclientprotocol/registry/main/codex-acp/agent.json`) and npm registry (`https://registry.npmjs.org/@agentclientprotocol/codex-acp`).
* Air CLI: Check `https://download.jetbrains.com/air-cli/stable/install.sh` and `https://download.jetbrains.com/air-cli/stable/version.txt` (with per-version `checksums.txt` and per-archive `.sha256`).

### 3. Execute Update

Run the update command from the repository root:

* For a specific agent, ACP bridge, or tool:
  ```bash
  nix run .#update-<name>
  # Alternatively: ./scripts/update_<name>.sh
  ```
* For all flakes:
  ```bash
  nix run .#update-flakes
  ```
* For isolated per-flake updates with build verification and CI failure triage:
  ```bash
  nix run .#ci-update-flakes -- --dry-run
  ```

### 4. Verify Metadata & Lockfiles

Ensure that:
* `pkgs/<category>/<name>/metadata.json` contains valid version, URLs, and SHA-256 hashes for all supported platforms (`x86_64-linux`, `aarch64-linux`, `aarch64-darwin`), as well as a valid `acp` block for Pattern 1 / Pattern 2 flakes.
* Sub-flake lock (`pkgs/<category>/<name>/flake.lock`) and root `flake.lock` are updated.

### 5. Verify Builds & Binaries

Verify that the derivation builds cleanly and the binary executes:

```bash
# Build derivation
nix build .#<name>

# Verify binary help output
./result/bin/<binary-name> --help

# Structural flake check
nix flake check
nix flake check ./pkgs/<category>/<name>
```

### 6. Commit Changes

Commit updates using Conventional Commits:
* Single flake: `chore(<name>): update to version <VERSION>`
* Multiple/All flakes: `chore(flakes): update all agent flakes`

## Agent Reference Table

### Integrated Agent Flakes (Pattern 1: `pkgs/agents/`)

| Agent | Flake Directory | Script | Upstream Source | ACP Mode & Registry ID |
|---|---|---|---|---|
| Junie | `pkgs/agents/junie` | `scripts/update_junie.sh` | JetBrains GitHub `update-info.jsonl` | `internal` (`junie`, `--acp=true`) |
| Cortex Code | `pkgs/agents/cortex-code` | `scripts/update_cortex_code.sh` | Snowflake S3 bucket manifest | `internal` (`cortex-code`, `acp serve`) |

### Standalone ACP Bridge Flakes (Pattern 2: `pkgs/acp/`)

| Agent Bridge | Flake Directory | Script | Upstream Source | ACP Registry ID & Type |
|---|---|---|---|---|
| Codex ACP | `pkgs/acp/codex-acp` | `scripts/update_codex_acp.sh` | npm `@agentclientprotocol/codex-acp` | `codex-acp` (npm package) |

### Standalone Agent Tools & Harness Bridges (Pattern 3: `pkgs/tools/`)

| Tool | Flake Directory | Script | Upstream Source | Binary |
|---|---|---|---|---|
| Air CLI | `pkgs/tools/air-cli` | `scripts/update_air_cli.sh` | `download.jetbrains.com/air-cli` (`stable/version.txt` & `checksums.txt`) | `air` |

## Adding a New Agent, ACP Bridge, or Tool to this Skill

When adding new agent tooling:
1. Verify upstream Home Manager status: check if the tool or agent CLI and module are already provided upstream.
2. Check `https://github.com/agentclientprotocol/registry` (`registry.json`):
   * If the agent is in upstream Home Manager and supports ACP natively (e.g., OpenCode via `opencode acp`), no flake is required.
   * If the agent is in upstream Home Manager and requires an external bridge, add it as a Standalone ACP Bridge (`pkgs/acp/<name>-acp/`, Pattern 2).
   * If the agent is not in upstream Home Manager, add it as an Integrated Agent Flake (`pkgs/agents/<name>/`, Pattern 1).
   * If the tool is a standalone cross-harness bridge, gateway, or utility not in upstream Home Manager, add it as a Standalone Agent Tool Flake (`pkgs/tools/<name>/`, Pattern 3).
3. Ensure the update script (`scripts/update_<name>.sh` or `scripts/update_<name>_acp.sh`) is registered in root `flake.nix` under `apps`, included in `update-flakes`, and listed as `<name>:pkgs/<category>/<name>:scripts/update_<name>.sh` in `FLAKES` inside `scripts/ci_update_and_triage.sh`.
4. Add an entry to the Agent Reference Table above.
