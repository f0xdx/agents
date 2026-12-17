{ pkgs, metadata, ... }:

pkgs.stdenv.mkDerivation {
  pname = "codex-acp";
  inherit (metadata) version;

  src = pkgs.fetchurl {
    url = metadata.distribution.tarball;
    inherit (metadata.distribution) sha256;
  };

  nativeBuildInputs = [ pkgs.makeWrapper ];

  sourceRoot = "package";

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/libexec/codex-acp

    cp -r dist package.json LICENSE README.md $out/libexec/codex-acp/

    makeWrapper "${pkgs.lib.getExe pkgs.nodejs}" "$out/bin/codex-acp" \
      --add-flags "$out/libexec/codex-acp/dist/index.js" \
      --set-default CODEX_PATH "codex"

    runHook postInstall
  '';

  meta = {
    description = "ACP (Agent Client Protocol) adapter for OpenAI Codex";
    homepage = "https://github.com/agentclientprotocol/codex-acp";
    license = pkgs.lib.licenses.asl20;
    platforms = builtins.attrNames metadata.systems;
    mainProgram = "codex-acp";
  };
}
