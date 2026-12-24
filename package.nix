{
  lib,
  buildNpmPackage,
  makeWrapper,
  nodejs,
}:
buildNpmPackage {
  pname = "comicsbot";
  version = "1.0.0";

  src = ./.;

  npmDepsHash = "sha256-RMznZqrUzemBEdSfPXTRpekYCEJSxsMgvXVnHyELiy4=";

  env.PUPPETEER_SKIP_DOWNLOAD = true;

  nativeBuildInputs = [makeWrapper];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib/comicsbot
    cp -r build config package.json $out/lib/comicsbot/
    mkdir -p $out/lib/comicsbot/node_modules
    cp -r node_modules/. $out/lib/comicsbot/node_modules/

    mkdir -p $out/bin
    makeWrapper ${lib.getExe nodejs} $out/bin/comicsbot \
      --add-flags "$out/lib/comicsbot/build/src/server.js"

    runHook postInstall
  '';

  meta = {
    description = "Rendering API server for comicslate.org (DokuWiki)";
    homepage = "https://github.com/dotdoom/comicsbot";
    license = lib.licenses.mit;
    mainProgram = "comicsbot";
  };
}
