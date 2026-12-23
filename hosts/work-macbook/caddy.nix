# Caddy on the work MacBook: HTTPS *.localhost names for local services (docs/omlx.md). It
# runs from nixpkgs as a user agent, with its data in ~/Library/Application Support/Caddy.
# Other files add sites to caddy.sites.
#
# The certificates come from Caddy's local authority. Its root is trusted in the System
# keychain, which covers browsers and curl; Node and Bun (opencode, pi) read it from
# NODE_EXTRA_CA_CERTS below.
{ config, lib, pkgs, vars, ... }:
let
  home = config.users.users.${vars.user}.home;
  cfg = config.caddy;
  root = "${home}/Library/Application Support/Caddy/pki/authorities/local/root.crt";
  caddyfile = pkgs.writeText "Caddyfile" (lib.concatStringsSep "\n" (lib.mapAttrsToList
    (address: body: ''
      ${address} {
      ${body}}
    '')
    cfg.sites));
in
{
  options.caddy.sites = lib.mkOption {
    type = lib.types.attrsOf lib.types.lines;
    default = { };
    description = "Caddyfile site blocks: the site address and the directives inside its braces.";
  };

  config = {
    caddy.sites."swamp.localhost" = ''
      @browser_root {
        path /
        header Accept *text/html*
      }
      redir @browser_root /dashboard 302
      reverse_proxy 127.0.0.1:9090
    '';

    # in terminals, and in apps started from the Dock or Finder
    home-manager.users.${vars.user}.home.sessionVariables.NODE_EXTRA_CA_CERTS = root;
    launchd.user.envVariables.NODE_EXTRA_CA_CERTS = root;

    # Trust Caddy's root in the System keychain when it isn't yet: on a new Mac, or after Caddy
    # makes a new root. Caddy makes it when it first starts, so a new Mac's first rebuild starts
    # Caddy and the next one trusts the root. macOS may ask to approve the change.
    system.activationScripts.postActivation.text = lib.mkAfter ''
      caddy_root=${lib.escapeShellArg root}
      if [ -s "$caddy_root" ] && ! /usr/bin/security verify-cert -c "$caddy_root" -p ssl >/dev/null 2>&1; then
        echo "trusting Caddy's local root in the System keychain..." >&2
        /usr/bin/security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$caddy_root" \
          || echo "warning: could not trust Caddy's root; HTTPS on *.localhost won't be trusted" >&2
      fi
    '';

    launchd.user.agents.caddy.serviceConfig = {
      ProgramArguments = [ "${pkgs.caddy}/bin/caddy" "run" "--config" "${caddyfile}" "--adapter" "caddyfile" ];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 10;
      StandardOutPath = "${home}/Library/Logs/caddy.log";
      StandardErrorPath = "${home}/Library/Logs/caddy.log";
    };
  };
}
