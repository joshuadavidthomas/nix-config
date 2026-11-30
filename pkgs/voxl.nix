# voxl (github.com/tembo/voxl): low-latency H.264-over-WebSocket desktop streaming server.
# Pinned to a main commit past v0.4.0 for PR #122 (wakes a sleeping macOS display instead of
# crash-looping under launchd). Builds against voxl's patched x264, which skips unchanged
# macroblocks for ~40% faster encoding.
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
  xorg,
  esbuild,
}:
let
  src = fetchFromGitHub {
    owner = "tembo";
    repo = "voxl";
    rev = "4f307cba485c31fdfde00a16a89678986bc5ed4d";
    hash = "sha256-Xcr+UsP8yGsyfBTvUivIIay4BPgc2bDGsXc5dc9DNkU=";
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
  version = "0.4.0-unstable-2026-11-27";

  inherit src;

  cargoHash = "sha256-gOTBObsLKZrxQD//BqzvfkaiGwnhIZdl/7xCq20mG6M=";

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
      xorg.libxcb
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
