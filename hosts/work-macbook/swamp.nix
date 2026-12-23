# swamp on the work MacBook (docs/swamp.md): one `swamp serve host`, a user agent, that serves
# every swamp repo it hosts behind one address, https://work-macbook.<tailnet>:8443, each repo at
# /w/<name>. swamp itself is swamp's own self-updating build in ~/.local/bin, not Nix's.
#
# The host's settings are ~/.config/swamp/host.yaml (listener, address, trust-proxy; by hand, not
# Nix, since serve host is a preview and its keys may change). Each workspace is a clone of its
# repo in ~/.swamp/workspaces/<name>, never a checkout anyone works in: a checkout that signs in
# to the serve keeps its own copy of the datastore, and two copies in one .swamp/ overwrite each
# other's sign-ins. A workspace's serve settings (auth, dashboard, schedules) are in the clone's
# .swamp/serve.yaml, its environment (AWS_PROFILE) in .swamp/serve.env, its vault keys in
# .swamp/secrets/.
#
# Tailscale Serve is the proxy: tailnet-only HTTPS on tailnetPort to the host's loopback port. Not
# 443: Caddy listens on *:443, the tailnet address included, and answers there first.
{ config, lib, pkgs, vars, ... }:
let
  home = config.users.users.${vars.user}.home;
  swamp = "${home}/.local/bin/swamp";
  configDir = "${home}/.config/swamp";

  port = 9100; # loopback only, as host.yaml's listen; Tailscale Serve answers for it on tailnetPort
  tailnetPort = 8443; # host.yaml's address

  tailscale = "/Applications/Tailscale.app/Contents/MacOS/Tailscale";
in
{
  launchd.user.agents.swamp-serve-host.serviceConfig = {
    ProgramArguments = [ swamp "serve" "host" ];
    WorkingDirectory = home;
    EnvironmentVariables = {
      HOME = home;
      # the workspaces' workflows run tools from here (deno, git, bun)
      PATH = lib.concatStringsSep ":" [
        "${home}/.local/bin"
        "${home}/.nix-profile/bin"
        "/etc/profiles/per-user/${vars.user}/bin"
        "/run/current-system/sw/bin"
        "/nix/var/nix/profiles/default/bin"
        "${config.homebrew.prefix}/bin"
        "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
      ];
      SWAMP_HOME = "${home}/.swamp";
      SWAMP_CONFIG_DIR = configDir;
      # A swamp-club collective token (scopes serve:*, oauth:manage) for OAuth setup and
      # username lookups without a device approval; made by hand, mode 600 (docs/swamp.md).
      SWAMP_API_KEY_FILE = "${configDir}/serve-host-api-key";
    };
    RunAtLoad = true;
    KeepAlive = true;
    ThrottleInterval = 10;
    ExitTimeOut = 60; # each serve drains its runs for up to 30 s
    StandardOutPath = "${home}/Library/Logs/swamp/host.log";
    StandardErrorPath = "${home}/Library/Logs/swamp/host.log";
  };

  # Tailscale Serve keeps this mapping itself; each switch sets it again, like tailscale.nix.
  home-manager.users.${vars.user} = { lib, ... }: {
    home.activation.swampTailscaleServe = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -x ${tailscale} ] \
        && [ "$(${tailscale} status --json 2>/dev/null | ${lib.getExe pkgs.jq} -r .BackendState)" = Running ]; then
        run ${tailscale} serve --bg --https=${toString tailnetPort} http://127.0.0.1:${toString port} >/dev/null \
          || warnEcho "tailscale: could not serve swamp's host on ${toString tailnetPort}; run 'rebuild' again"
      fi
    '';
  };
}
