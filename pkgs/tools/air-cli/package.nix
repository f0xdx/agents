{ pkgs, metadata, ... }:

pkgs.stdenv.mkDerivation {
  pname = "air-cli";
  version = metadata.version;

  src = pkgs.fetchurl {
    url = metadata.systems."${pkgs.stdenv.hostPlatform.system}".url;
    sha256 = metadata.systems."${pkgs.stdenv.hostPlatform.system}".sha256;
  };

  nativeBuildInputs = [ pkgs.installShellFiles ];

  sourceRoot = ".";

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin

    BINARY=$(find . -name "air" -type f | head -n 1)
    if [ -z "$BINARY" ]; then
      echo "Error: Could not find air binary in archive"
      ls -R
      exit 1
    fi

    cp "$BINARY" $out/bin/air
    chmod +x $out/bin/air

    ${pkgs.lib.optionalString (pkgs.stdenv.buildPlatform.canExecute pkgs.stdenv.hostPlatform) ''
      COMPLETION_HOME="$(mktemp -d)"
      installShellCompletion --cmd air \
        --bash <(HOME="$COMPLETION_HOME" "$out/bin/air" completion bash) \
        --zsh <(HOME="$COMPLETION_HOME" "$out/bin/air" completion zsh) \
        --fish <(HOME="$COMPLETION_HOME" "$out/bin/air" completion fish)
      rm -rf "$COMPLETION_HOME"
    ''}

    runHook postInstall
  '';

  meta = with pkgs.lib; {
    description = "JetBrains Air CLI for bridging AI coding agents to JetBrains AI";
    homepage = "https://www.jetbrains.com/help/air/cli-about.html";
    license = licenses.unfree;
    platforms = builtins.attrNames metadata.systems;
    mainProgram = "air";
  };
}
