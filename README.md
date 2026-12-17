# Agent Flakes

[![Update Flakes](https://github.com/f0xdx/agents/actions/workflows/update-flakes.yml/badge.svg)](https://github.com/f0xdx/agents/actions/workflows/update-flakes.yml)

A curated collection of [Nix Flakes](https://nixos.wiki/wiki/Flakes),
[Home Manager](https://github.com/nix-community/home-manager) modules, and
Nixpkgs overlays for AI coding agents,
[Agent Client Protocol (ACP)](https://agentclientprotocol.com/) adapters, and
cross-harness agent tools.

All packages are updated daily via automated CI, locked with fixed-output hashes
for pure Nix evaluation, and supported across `x86_64-linux`, `aarch64-linux`,
and `aarch64-darwin`.

> [!NOTE]
> This project is in alpha state, so expect breaking changes.

## Overview

This repository complements upstream Home Manager by packaging agent tooling
where upstream gaps exist:

* Standalone CLI coding agents not yet available in upstream Nixpkgs or Home
  Manager (`pkgs/agents/`)
* Companion ACP adapter servers for upstream agents that do not natively speak
  ACP (`pkgs/acp/`)
* Cross-harness agent tools and bridging utilities (`pkgs/tools/`)
* A uniform Home Manager ACP contract
  (`programs.<agent>.acp.{enable,command,args,env}`) so editors like Zed,
  Neovim, and Emacs can configure any agent's ACP server identically

Each tool lives in its own self-contained flake under [`pkgs/`](./pkgs) and can
be consumed either individually (`?dir=pkgs/<category>/<name>`) or through the
root aggregate flake.

---

## Available Packages

### Agent CLIs (`pkgs/agents/`)

| Package | Attribute | Description | ACP Support | License | Sub-Flake |
| --- | --- | --- | --- | --- | --- |
| Junie | `junie` | JetBrains Junie CLI coding agent | Native (`junie --acp=true`) | Proprietary ([Terms](https://junie.jetbrains.com/)) | [`pkgs/agents/junie`](./pkgs/agents/junie) |
| Cortex Code | `cortex-code` | Snowflake Cortex Code CLI agent (`coco`) | Native (`cortex-code acp serve`) | Proprietary ([Terms](https://docs.snowflake.com/en/user-guide/cortex-code/cortex-code-cli)) | [`pkgs/agents/cortex-code`](./pkgs/agents/cortex-code) |

### Standalone ACP Bridges (`pkgs/acp/`)

Companion bridges from the
[ACP Registry](https://github.com/agentclientprotocol/registry) for agents whose
CLI is already packaged in upstream Home Manager:

| Package | Attribute | Description | Upstream Distribution | License | Sub-Flake |
| --- | --- | --- | --- | --- | --- |
| Codex ACP | `codex-acp` | OpenAI Codex ACP adapter | npm (`@agentclientprotocol/codex-acp`) | [Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0) | [`pkgs/acp/codex-acp`](./pkgs/acp/codex-acp) |

### Agent Tools & Harness Bridges (`pkgs/tools/`)

| Package | Attribute | Description | Binaries | License | Sub-Flake |
| --- | --- | --- | --- | --- | --- |
| Air CLI | `air-cli` | JetBrains Air CLI local proxy and harness bridge connecting agents to JetBrains AI | `air` (plus optional `air-<agent>` wrappers via HM) | Proprietary ([User Agreement](https://www.jetbrains.com/legal/docs/terms/jetbrains-ai-platform/)) | [`pkgs/tools/air-cli`](./pkgs/tools/air-cli) |

---

## Quick Start

Run any tool directly without installing it permanently:

```bash
nix run github:f0xdx/agents#junie -- --help
nix run github:f0xdx/agents#cortex-code -- --help
nix run github:f0xdx/agents#codex-acp -- --help
nix run github:f0xdx/agents#air-cli -- --help
```

---

## Usage

### 1. Add to Your `flake.nix`

You can reference either the root repository flake (to access all packages,
modules, and overlays) or an individual sub-flake using `?dir=`:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Option A: Root flake aggregating all packages, modules, and overlays
    agents.url = "github:f0xdx/agents";

    # Option B: Individual sub-flakes (only fetches metadata for that specific tool)
    junie.url = "github:f0xdx/agents?dir=pkgs/agents/junie";
    codex-acp.url = "github:f0xdx/agents?dir=pkgs/acp/codex-acp";
    air-cli.url = "github:f0xdx/agents?dir=pkgs/tools/air-cli";
  };
}
```

### 2. Home Manager Configuration

Import the desired module(s) from `agents.homeManagerModules` (or from the
individual sub-flake):

```nix
{ inputs, ... }:
{
  imports = [
    inputs.agents.homeManagerModules.junie
    inputs.agents.homeManagerModules.cortex-code
    inputs.agents.homeManagerModules.codex-acp
    inputs.agents.homeManagerModules.air-cli
  ];

  # Repository-managed Agent CLI with native ACP support
  programs.junie = {
    enable = true;
    acp.enable = true;
    settings = { };
  };

  # Upstream Home Manager Agent CLI paired with a Standalone ACP Bridge
  programs.codex = {
    enable = true;
    acp.enable = true;
  };

  # JetBrains Air CLI with declarative one-off harness bridge wrappers
  programs.air-cli = {
    enable = true;
    settings = {
      # Merged in-place into ~/.jetbrains-central/config.json on activation,
      # preserving runtime credentials (proxy_secret, ai_access).
      proxy_port = 19516;
      log_level = "info";
    };
    bridges = {
      claude.enable = true;   # installs `air-claude`
      codex.enable = true;    # installs `air-codex`
      junie.enable = true;    # installs `air-junie`
    };
  };
}
```

#### Consuming the Uniform ACP Contract in Editors

Every agent module in this repository exposes read-only `acp.command`,
`acp.args`, and `acp.env` options when `acp.enable = true`. You can wire them
directly into your editor configuration (such as Zed):

```nix
{ config, ... }:
{
  programs.zed-editor.userSettings.agent_servers = {
    junie = {
      command = config.programs.junie.acp.command;
      args = config.programs.junie.acp.args;
      env = config.programs.junie.acp.env;
    };
    codex = {
      command = config.programs.codex.acp.command;
      args = config.programs.codex.acp.args;
      env = config.programs.codex.acp.env;
    };
  };
}
```

### 3. Nixpkgs Overlays & Development Shells

Apply `agents.overlays.default` (or a tool-specific overlay such as
`agents.overlays.junie`) to expose the packages directly on `pkgs`:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    agents.url = "github:f0xdx/agents";
  };

  outputs = { self, nixpkgs, flake-utils, agents }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ agents.overlays.default ];
        };
      in
      {
        devShells.default = pkgs.mkShell {
          packages = with pkgs; [
            junie         # provides `junie`
            cortex-code   # provides `cortex-code` and `coco`
            codex-acp     # provides `codex-acp`
            air-cli       # provides `air` (attribute `air-cli` avoids shadowing `nixpkgs#air`)
          ];
        };
      });
}
```

---

## Licenses & Unfree Packages

Several upstream agent binaries and tools packaged in this repository are
distributed under proprietary licenses:

* Junie is governed by the
  [JetBrains Junie License Terms](https://junie.jetbrains.com/)
* Cortex Code is governed by the
  [Snowflake Cortex Code CLI Terms](https://docs.snowflake.com/en/user-guide/cortex-code/cortex-code-cli)
* Air CLI is governed by the
  [JetBrains Air User Agreement](https://www.jetbrains.com/legal/docs/terms/jetbrains-ai-platform/)

To allow pure flake evaluation (`nix build`, `nix run`) without requiring global
`--impure` flags or system-wide `allowUnfree = true`, this repository configures
a scoped `allowUnfreePredicate` limited strictly to the unfree packages managed
here (`junie`, `cortex-code`, and `air-cli`). By using these flakes, you
acknowledge and agree to the respective upstream license terms. Open-source
packages in this collection (such as `codex-acp` under Apache-2.0) are governed
by their respective permissive licenses.

---

## Maintenance & Contributing

All flakes in this repository are automatically checked and updated daily via
GitHub Actions. Inside `nix develop`, all project tasks are exposed via
[`just`](./justfile):

```bash
# List all update, format, lint, check, and build targets
just

# Update all sub-flakes and root flake.lock (or a single flake)
just update
just update junie

# Format, lint, and verify the repository
just fmt
just lint
just verify
```

You can also run update apps directly without entering the dev shell
(`nix run .#update-flakes`, `nix run .#update-junie`, etc.).

For full details on the repository architecture, adding new agents, ACP bridges,
or tools, running the local development shell, and how automated daily updates
and AI failure triage work, see [CONTRIBUTING.md](./CONTRIBUTING.md).
