# voxl on the Mac mini: headless browser remote desktop over Tailscale Serve (docs/voxl.md).
# Runs a virtual 60 Hz HiDPI display daemon (CGVirtualDisplay) alongside voxl, both as
# nix-darwin user LaunchAgents inside the Aqua GUI session. voxl is copied into
# /Applications/Voxl.app only when its Nix store path changes, so unrelated rebuilds keep
# macOS Screen Recording and Accessibility (TCC) grants intact.
{ config, lib, pkgs, vars, tailnetName, ... }:
let
  home = config.users.users.${vars.user}.home;
  tailscale = "/Applications/Tailscale.app/Contents/MacOS/Tailscale";
  voxlHost = "${tailnetName}.${vars.tailnet}";
  voxlPort = 6901;
  voxlApp = "/Applications/Voxl.app";
  voxlBin = "${voxlApp}/Contents/MacOS/voxl";
  voxlDisplay = pkgs.callPackage ./voxl-display.nix { };
  voxlPlist = pkgs.writeText "voxl-Info.plist" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>CFBundleExecutable</key>
      <string>voxl</string>
      <key>CFBundleIdentifier</key>
      <string>io.tembo.voxl</string>
      <key>CFBundleName</key>
      <string>Voxl</string>
      <key>CFBundlePackageType</key>
      <string>APPL</string>
      <key>LSUIElement</key>
      <true/>
    </dict>
    </plist>
  '';
in
{
  # Virtual audio loopback device so voxl can play the browser's microphone into macOS apps.
  # Requires a reboot (or `sudo killall coreaudiod`) after first install to appear in CoreAudio.
  homebrew.casks = [
    "blackhole-2ch"
  ];

  # Maintain /Applications/Voxl.app with a stable path and bundle identifier before launchd
  # loads the user agent. Skip copy/re-sign when the Nix store path is unchanged so TCC grants
  # survive unrelated rebuilds.
  system.activationScripts.applications.text = lib.mkAfter ''
    voxl_src=${lib.escapeShellArg "${pkgs.voxl}/bin/voxl"}
    voxl_app=${lib.escapeShellArg voxlApp}
    voxl_stamp="$voxl_app/Contents/.nix-source"
    if [ ! -x "$voxl_app/Contents/MacOS/voxl" ] || [ "$(cat "$voxl_stamp" 2>/dev/null || true)" != "$voxl_src" ]; then
      mkdir -p "$voxl_app/Contents/MacOS"
      install -m 0755 "$voxl_src" "$voxl_app/Contents/MacOS/voxl"
      install -m 0644 ${lib.escapeShellArg voxlPlist} "$voxl_app/Contents/Info.plist"
      /usr/bin/codesign --force --sign - --identifier io.tembo.voxl "$voxl_app"
      printf '%s\n' "$voxl_src" > "$voxl_stamp"
      voxl_uid="$(/usr/bin/id -u ${lib.escapeShellArg vars.user} 2>/dev/null || true)"
      if [ -n "$voxl_uid" ]; then
        /bin/launchctl kickstart -k "gui/$voxl_uid/org.nixos.voxl" 2>/dev/null || true
      fi
    fi
  '';

  # Virtual 60 Hz HiDPI display with 16:10, MacBook Pro, 16:9, and split-screen modes so
  # `voxl --enable-resize=true` matches any browser window cleanly without letterboxing.
  launchd.user.agents.voxl-display = {
    serviceConfig = {
      ProgramArguments = [ "${voxlDisplay}/bin/voxl-display" ];
      LimitLoadToSessionType = "Aqua";
      ProcessType = "Interactive";
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 2;
      StandardOutPath = "${home}/Library/Logs/voxl-display.log";
      StandardErrorPath = "${home}/Library/Logs/voxl-display.log";
    };
  };

  launchd.user.agents.voxl = {
    serviceConfig = {
      ProgramArguments = [
        voxlBin
        "--addr=127.0.0.1"
        "--port=${toString voxlPort}"
        "--title=Mac mini"
        "--enable-basic-auth=false"
        "--allowed-hosts=${voxlHost}"
        "--enable-resize=true"
        "--capture-scale=2"
        "--max-capture-pixels=11000000"
        "--encoder-threads=4"
        "--microphone-enabled=true"
      ];
      LimitLoadToSessionType = "Aqua";
      ProcessType = "Interactive";
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 2;
      StandardOutPath = "${home}/Library/Logs/voxl.log";
      StandardErrorPath = "${home}/Library/Logs/voxl.log";
    };
  };

  home-manager.users.${vars.user} = { lib, ... }: {
    # Also puts `voxl` on PATH and keeps pkgs.voxl rooted against Nix GC.
    home.packages = [ pkgs.voxl ];

    # Expose voxl over HTTPS on the tailnet (browsers require HTTPS for WebCodecs).
    home.activation.voxlTailscaleServe = lib.hm.dag.entryAfter [ "tailscaleSettings" ] ''
      if [ -x ${tailscale} ] \
        && [ "$(${tailscale} status --json 2>/dev/null | ${lib.getExe pkgs.jq} -r .BackendState)" = Running ]; then
        run ${tailscale} serve --bg --yes --https=${toString voxlPort} http://127.0.0.1:${toString voxlPort} \
          || warnEcho "voxl: could not configure tailscale serve; run 'rebuild' again"
      fi
    '';
  };
}
