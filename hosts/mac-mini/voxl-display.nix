# Compiles voxl-display.m against macOS Foundation + CoreGraphics (CGVirtualDisplay).
{ lib, stdenv }:
stdenv.mkDerivation {
  pname = "voxl-display";
  version = "0.1.0";

  dontUnpack = true;

  buildPhase = ''
    runHook preBuild
    $CC -O2 -Wall -Wextra -Werror -fobjc-arc \
      -framework Foundation -framework CoreGraphics \
      ${./voxl-display.m} -o voxl-display
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 voxl-display $out/bin/voxl-display
    runHook postInstall
  '';

  meta = {
    description = "Virtual 60 Hz HiDPI display daemon for headless macOS voxl streaming";
    mainProgram = "voxl-display";
    platforms = lib.platforms.darwin;
  };
}
