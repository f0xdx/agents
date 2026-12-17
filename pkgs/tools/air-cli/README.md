# JetBrains Air CLI Nix Flake

This flake provides
[JetBrains Air CLI](https://www.jetbrains.com/help/air/cli-about.html) (binary
`air`) as a Nix package and Home Manager module with declarative one-off harness
bridge wrappers.

Air CLI runs a local authenticating reverse proxy (`127.0.0.1:19516`) that
bridges terminal AI coding agents (Claude Agent, OpenAI Codex, Junie, Google
Antigravity, Pi, and GitHub Copilot) to your JetBrains Account and JetBrains AI
subscription.

## Usage

### 1. Add as an input to your system or home-manager flake

In your `flake.nix`:

```nix
{
  inputs = {
    # OPTION A: Reference the Air CLI flake directly
    air-cli.url = "github:<your-username>/agents?dir=pkgs/tools/air-cli";

    # OPTION B: Reference the root repository aggregate
    agents.url = "github:<your-username>/agents";
  };

  outputs = { self, nixpkgs, ... }@inputs: {
    # ...
  };
}
```

### 2. Use the Home Manager Module

In your Home Manager configuration:

```nix
{ pkgs, inputs, ... }: {
  imports = [
    # If using OPTION A
    inputs.air-cli.homeManagerModules.air-cli

    # If using OPTION B
    # inputs.agents.homeManagerModules.air-cli
  ];

  programs.air-cli = {
    enable = true;
    # Optional: package = inputs.air-cli.packages.${pkgs.stdenv.hostPlatform.system}.air-cli;

    settings = {
      # Merged in-place into ~/.jetbrains-central/config.json on activation.
      # Runtime fields managed by Air CLI (proxy_secret, ai_access) are preserved.
      # release_track defaults to cfg.package.version to prevent out-of-band self-updates.
      proxy_port = 19516;
      log_level = "info";
      "approve-all-policies" = true;
      google_analytics_accepted = false;
    };

    # Declarative one-off harness bridge wrappers (wrap `air agents run <agent>`)
    # These never mutate agent config files, so they work cleanly alongside read-only
    # Home Manager store symlinks.
    bridges = {
      claude.enable = true;   # installs `air-claude`
      codex.enable = true;    # installs `air-codex`
      junie.enable = true;    # installs `air-junie`
      agy.enable = true;      # installs `air-agy`
      pi.enable = true;       # installs `air-pi`
      copilot = {
        enable = true;        # installs `air-copilot`
        provider = "anthropic";
        model = "claude-sonnet-5";
      };
    };
  };
}
```

Each bridge under `programs.air-cli.bridges.<agent>` supports:

* `enable`: enables and installs the wrapper command into `home.packages`.
* `commandName`: executable name on `PATH` (defaults to `air-<agent>`).
* `targetPackage`: optional package providing the agent CLI binary (prepended to
  `PATH` inside the wrapper; auto-detected from
  `config.programs.<agent>.package` when enabled for `claude-code`, `codex`, or
  `junie`).
* `extraArgs`: default arguments forwarded to the target agent after `--`.
* `package` (read-only): generated wrapper derivation.
* `command` (read-only): absolute path to the wrapper executable (for composing
  into editor ACP configs or custom scripts).

### 3. Authenticate and Run Bridged Agents

Because `air` manages OAuth tokens in your system keychain and stores a local
`proxy_secret` in `~/.jetbrains-central/config.json`, authentication is
performed at runtime:

* Authenticate with your JetBrains Account:

  ```bash
  air login
  ```

* Launch a bridged agent via a declarative wrapper (leaves agent config files
  untouched):

  ```bash
  air-codex "explain this code"
  ```

* Or invoke one-off routing directly through `air`:

  ```bash
  air agents run codex -- "explain this code"
  ```

* Connect an agent permanently by editing its configuration file in place
  (requires the target agent's configuration file to be writable rather than a
  read-only Nix store symlink):

  ```bash
  air agents add codex
  ```

* Check authentication, proxy, and agent status, or inspect gateway logs:

  ```bash
  air status
  air gateway log
  ```

### 4. Use the Package Directly

```nix
{ pkgs, inputs, ... }: {
  home.packages = [
    inputs.air-cli.packages.${pkgs.stdenv.hostPlatform.system}.air-cli
  ];
}
```

The package provides the `air` binary and installs shell completions for Bash,
Zsh, and Fish.

## Maintenance

The binary metadata (URLs and SHA-256 hashes) is stored in `metadata.json`. To
update to the latest version of Air CLI, run the update command from the root
repository:

```bash
nix run .#update-air-cli
```

Alternatively, you can use the unified `.agents/skills/update-agent-flake` skill
to automate this process.

## License

JetBrains Air CLI is proprietary software provided by JetBrains s.r.o. and
governed by the
[JetBrains Air User Agreement](https://www.jetbrains.com/legal/docs/terms/jetbrains-ai-platform/).

This Nix derivation is marked with `meta.license = licenses.unfree;`.
