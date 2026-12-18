# voxl (github.com/tembo/voxl): low-latency H.264-over-WebSocket desktop streaming server.
# Upstream releases only a source crate, so this builds from source against voxl's patched x264,
# which skips unchanged macroblocks for ~40% faster encoding.
{
  lib,
  stdenv,
  fetchFromGitHub,
  rustPlatform,
  pkg-config,
  x264,
  libopus,
  libyuv,
  libpulseaudio,
  libxcb,
  esbuild,
}:
let
  version = "0.4.1";

  src = fetchFromGitHub {
    owner = "tembo";
    repo = "voxl";
    tag = "v${version}";
    hash = "sha256-G7NILkykICErYdG9/Wd1Pog3USSKZZMp2TQlcsjKmG4=";
  };

  patchedX264 = x264.overrideAttrs (old: {
    patches =
      (old.patches or [ ])
      ++ map (p: "${src}/patches/x264/${p}") [
        "0001-Skip-constant-macroblocks-without-analysing-them.patch"
        "0002-Copy-only-the-input-macroblocks-that-changed.patch"
        "0003-Filter-only-the-lowres-blocks-whose-input-changed.patch"
        "0004-Copy-large-changes-whole-and-changed-luma-with-the-S.patch"
        "0005-Skip-constant-macroblocks-only-where-the-full-path-would-at-emergency-QPs.patch"
        "0006-Align-changed-luma-runs-to-the-AVX-512-copy-s-64-bytes.patch"
      ];
  });
in
rustPlatform.buildRustPackage {
  pname = "voxl";
  inherit version;

  inherit src;

  cargoHash = "sha256-Pwo9zmv36MxBxBjWmzoHKq5+ArRCE3gCyI006EYhENY=";

  nativeBuildInputs = [
    pkg-config
    rustPlatform.bindgenHook
    esbuild
  ];

  buildInputs =
    [
      patchedX264
      libopus
    ]
    ++ lib.optionals stdenv.hostPlatform.isLinux [
      libyuv
      libpulseaudio
      libxcb
    ];

  meta = {
    description = "Low-latency desktop streaming server (H.264 over WebSocket)";
    homepage = "https://github.com/tembo/voxl";
    license = lib.licenses.gpl2Only; # MIT code linked against GPL-2.0 x264
    mainProgram = "voxl";
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
    ];
  };
}
