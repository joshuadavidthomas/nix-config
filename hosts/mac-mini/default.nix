# The Mac mini: micro-hunter's services and headless voxl streaming. Its account is in mac.json.
{ config, pkgs, vars, ... }: {
  imports = [ ./voxl.nix ];

  # Headless operation (dummy 4K HDMI plug): keep both the machine and the virtual display awake
  # so ScreenCaptureKit stays attached. `power.restartAfterPowerFailure` is omitted because
  # `systemsetup -getRestartPowerFailure` reports unsupported on Apple Silicon (pmset autorestart
  # is already 1).
  power.sleep = {
    computer = "never";
    display = "never";
  };

  # Keep the remote Dock on the left edge so it doesn't clash with a local MacBook's bottom Dock
  # when viewing the Mac mini in voxl.
  system.defaults.dock.orientation = "left";

  # micro-hunter's Reddit proxy and the Cloudflare Tunnel that the Worker reaches it through.
  # Boot services that run as vars.user, so a restart brings them back without a login. node
  # comes from Nix; cloudflared from Homebrew (brews below), so it stays current. The script and
  # its secrets (proxy.env, cookie.txt, tunnel-token) are still files in this directory.
  launchd.daemons =
    let
      dir = "${config.users.users.${vars.user}.home}/Library/Application Support/micro-hunter";
      service = log: args: {
        serviceConfig = {
          ProgramArguments = args;
          UserName = vars.user;
          GroupName = "staff";
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 10;
          StandardOutPath = "${dir}/${log}.log";
          StandardErrorPath = "${dir}/${log}.log";
        };
      };
    in
    {
      micro-hunter-reddit = service "proxy" [ "${pkgs.nodejs}/bin/node" "${dir}/reddit.mjs" ];
      micro-hunter-tunnel = service "tunnel" [
        "${config.homebrew.prefix}/bin/cloudflared" "tunnel" "--no-autoupdate" "run" "--token-file" "${dir}/tunnel-token"
      ];
    };

  homebrew.brews = [
    "cloudflared" # the micro-hunter tunnel above; Cloudflare supports a release for about a year
  ];

  # Keep local Ollama models on the external APFS NVMe dock instead of the 256 GB internal SSD.
  home-manager.users.${vars.user}.home.sessionVariables.OLLAMA_MODELS = "/Volumes/Data/Models/ollama";
}
