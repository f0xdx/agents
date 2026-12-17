{ self, ... }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.air-cli;
  jsonFormat = pkgs.formats.json { };
  system = pkgs.stdenv.hostPlatform.system;
  effectiveSettings = {
    release_track = cfg.package.version;
  }
  // cfg.settings;
  settingsFile = jsonFormat.generate "air-cli-settings.json" effectiveSettings;

  detectProgramPackage =
    programName:
    if
      (config.programs ? ${programName})
      && (config.programs.${programName}.enable or false)
      && ((config.programs.${programName}.package or null) != null)
    then
      config.programs.${programName}.package
    else
      null;

  bridgeSpecs = {
    claude = {
      label = "Claude Agent";
      hmProgram = "claude-code";
    };
    codex = {
      label = "OpenAI Codex";
      hmProgram = "codex";
    };
    junie = {
      label = "JetBrains Junie";
      hmProgram = "junie";
    };
    agy = {
      label = "Google Antigravity";
      hmProgram = null;
    };
    pi = {
      label = "Pi";
      hmProgram = null;
    };
    copilot = {
      label = "GitHub Copilot";
      hmProgram = null;
    };
  };

  mkBridgePackage =
    name: bridgeCfg:
    let
      isCopilot = name == "copilot";
      airRunArgs = [
        "agents"
        "run"
        name
      ]
      ++ lib.optionals isCopilot (
        [ "--provider=${bridgeCfg.provider}" ]
        ++ lib.optional (bridgeCfg.model != null) "--model=${bridgeCfg.model}"
      );
      airRunArgsStr = lib.escapeShellArgs airRunArgs;
      extraArgsStr = lib.escapeShellArgs bridgeCfg.extraArgs;
    in
    pkgs.writeShellApplication {
      name = bridgeCfg.commandName;
      runtimeInputs = [
        cfg.package
      ]
      ++ lib.optional (bridgeCfg.targetPackage != null) bridgeCfg.targetPackage;
      text =
        if bridgeCfg.extraArgs == [ ] then
          ''
            exec air ${airRunArgsStr} -- "$@"
          ''
        else
          ''
            exec air ${airRunArgsStr} -- ${extraArgsStr} "$@"
          '';
    };

  mkBridgeOption =
    name: spec:
    let
      isCopilot = name == "copilot";
      defaultTargetPkg = if spec.hmProgram != null then detectProgramPackage spec.hmProgram else null;
      bridgeCfg = cfg.bridges.${name};
      wrapperPkg = mkBridgePackage name bridgeCfg;
    in
    {
      enable = lib.mkEnableOption "declarative Air CLI bridge wrapper for ${spec.label}";

      commandName = lib.mkOption {
        type = lib.types.str;
        default = "air-${name}";
        description = "Executable name for the ${spec.label} Air CLI bridge wrapper.";
      };

      targetPackage = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = defaultTargetPkg;
        description = ''
          Optional package providing the ${spec.label} CLI binary. When set, its bin/
          directory is prepended to PATH inside the bridge wrapper so `air agents run ${name}`
          always locates the harness even in non-interactive environments.
        '';
      };

      extraArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional default arguments forwarded to ${spec.label} after `--`.";
      };

      package = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        default = wrapperPkg;
        description = "Generated wrapper package for the ${spec.label} Air CLI bridge.";
      };

      command = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
        default = "${bridgeCfg.package}/bin/${bridgeCfg.commandName}";
        description = "Resolved executable path for the ${spec.label} Air CLI bridge wrapper.";
      };
    }
    // lib.optionalAttrs isCopilot {
      provider = lib.mkOption {
        type = lib.types.enum [
          "openai"
          "anthropic"
        ];
        default = "openai";
        description = "Model provider required by `air agents run copilot` (`openai` or `anthropic`).";
      };

      model = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional model ID passed via `--model` to `air agents run copilot`.";
      };
    };

  enabledBridges = lib.filter (b: b.enable) (lib.attrValues cfg.bridges);
  enabledCommandNames = map (b: b.commandName) enabledBridges;
in
{
  options.programs.air-cli = {
    enable = lib.mkEnableOption "JetBrains Air CLI";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${system}.air-cli;
      description = "The air-cli package to use.";
    };

    settings = lib.mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = ''
        User-configurable settings merged into ~/.jetbrains-central/config.json.
        Supported keys include proxy_port, log_level, release_track,
        approve-all-policies, and google_analytics_accepted.
        Runtime state written by Air CLI (such as proxy_secret and ai_access) is preserved.
      '';
    };

    bridges = lib.mapAttrs mkBridgeOption bridgeSpecs;
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = builtins.length enabledCommandNames == builtins.length (lib.unique enabledCommandNames);
        message = "programs.air-cli.bridges: enabled bridges must have unique commandName values.";
      }
      {
        assertion = !(builtins.elem "air" enabledCommandNames);
        message = "programs.air-cli.bridges: bridge commandName cannot be 'air' because it collides with the Air CLI binary.";
      }
    ];

    home.packages = [ cfg.package ] ++ map (b: b.package) enabledBridges;

    home.activation.airCliConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      CONFIG_DIR="$HOME/.jetbrains-central"
      CONFIG_FILE="$CONFIG_DIR/config.json"
      $DRY_RUN_CMD mkdir -p "$CONFIG_DIR"
      if [ -L "$CONFIG_FILE" ]; then
        $DRY_RUN_CMD rm -f "$CONFIG_FILE"
      fi
      if [ -f "$CONFIG_FILE" ]; then
        if [ -z "''${DRY_RUN:-}" ]; then
          TMP_FILE=$(mktemp "$CONFIG_DIR/.config.json.XXXXXX")
          if ${pkgs.lib.getExe pkgs.jq} -s '.[0] * .[1]' "$CONFIG_FILE" "${settingsFile}" > "$TMP_FILE" 2>/dev/null; then
            chmod 600 "$TMP_FILE"
            mv -f "$TMP_FILE" "$CONFIG_FILE"
          else
            rm -f "$TMP_FILE"
            cp "${settingsFile}" "$CONFIG_FILE"
            chmod 600 "$CONFIG_FILE"
          fi
        fi
      else
        $DRY_RUN_CMD cp "${settingsFile}" "$CONFIG_FILE"
        $DRY_RUN_CMD chmod 600 "$CONFIG_FILE"
      fi
    '';
  };
}
