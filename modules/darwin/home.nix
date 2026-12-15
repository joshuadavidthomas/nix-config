{ config, osConfig, lib, pkgs, inputs, vars, configName, ... }:
{
  imports = [ ./feed-apps.nix ./helium.nix ./hex.nix ./login-items.nix ./rex.nix ./shortcuts.nix ./tailscale.nix ./thaw.nix ./tinycast.nix ];

  # Apply this Mac's configuration from ~/.nix-config, whatever macOS calls the Mac; extra arguments pass through
  # (e.g. `rebuild --rollback`). The first time, it copies the opnix token from 1Password
  # (modules/secrets.nix).
  home.packages = [
    # the yonder CLI, the release the lab boxes run (flake.lock, named in overlay.nix); reads
    # the fabric's coordinator from ~/.config/yonder/config (docs/yonder.md)
    pkgs.yonder
    pkgs.xcodegen # generates .xcodeproj files for iOS apps
    pkgs.xcodes # installs and switches Xcode versions (wraps aria2)
    (pkgs.writeShellScriptBin "rebuild" ''
      if ! sudo test -s /etc/opnix-token; then
        if token=$(/usr/local/bin/op ${lib.escapeShellArgs vars.opnixTokenArgs}) && [ -n "$token" ]; then
          printf '%s\n' "$token" | sudo sh -c 'umask 077; cat > /etc/opnix-token'
          sudo launchctl kickstart -k system/org.nixos.opnix-secrets 2>/dev/null || true
        else
          echo "rebuild: couldn't read the opnix token from 1Password; secrets won't update" >&2
        fi
      fi
      # Install Xcode once via xcodes when no Xcode bundle is in /Applications yet. Runs here as
      # your user before sudo darwin-rebuild so xcodes can use your Keychain and TTY for Apple ID
      # + 2FA. darwin-rebuild's preActivation then symlinks /Applications/Xcode.app, accepts the
      # license and downloads the Metal Toolchain.
      rollback=
      for arg in "$@"; do
        if [ "$arg" = "--rollback" ]; then rollback=1; break; fi
      done
      if [ -z "$rollback" ] && [ -t 0 ]; then
        has_xcode=
        for app in /Applications/Xcode.app /Applications/Xcode-*.app; do
          if [ -d "$app/Contents/Developer" ]; then
            has_xcode=1
            break
          fi
        done
        if [ -z "$has_xcode" ]; then
          echo "rebuild: no Xcode in /Applications; installing the latest release with xcodes..." >&2
          if ! ${lib.getExe' pkgs.xcodes "xcodes"} install --latest --select --experimental-unxip --empty-trash; then
            echo "rebuild: xcodes failed to install Xcode; continuing without it" >&2
          fi
        fi
      fi
      # sudo leaves out your Nix config and so gh's GitHub token (home/nix.nix); root needs
      # the token to fetch private inputs (yonder)
      tokens=${lib.escapeShellArg "${config.xdg.configHome}/nix/access-tokens.conf"}
      if [ -r "$tokens" ]; then export NIX_CONFIG="$(cat "$tokens")"; fi
      exec sudo --preserve-env=NIX_CONFIG /run/current-system/sw/bin/darwin-rebuild switch --flake "$HOME/.nix-config#${configName}" "$@"
    '')
  ];

  home.sessionVariables.HOMEBREW_NO_ENV_HINTS = "1";

  # macOS's own man is used here (home-manager's default on darwin), so there are no
  # man-db caches to build; the fish module turns this on by default.
  programs.man.generateCaches = false;

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    includes = [ "~/.orbstack/ssh/config" ];
    settings."*".IdentityAgent =
      ''"~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"'';
    # The agent holds more keys than sshd's MaxAuthTries (6), so name the one the lab
    # trusts (modules/nixos/server.nix) instead of letting ssh offer them all.
    settings."lab-*" = {
      # the lab boxes' account, which can differ from this Mac's (flake.nix)
      User = (import ../../vars.nix).user;
      IdentityFile = "~/.ssh/lab.pub";
      IdentitiesOnly = "yes";
    };
    # yonder machines (`ssh dev.internal`): microVMs on the lab boxes, reached by name over
    # the tailnet. Their user is `agent`. Interim: every guest on a lab box trusts every
    # SSH_AUTHORIZED_KEY* in that box's /etc/yonder/secrets.env, which holds this key as
    # SSH_AUTHORIZED_KEY_MAC. When yonder passes keys per machine (yonder.dev
    # wiki/designs/amp-runner-auth.md), this stays the same; only which machines trust the
    # key changes.
    settings."*.internal" = {
      User = "agent";
      IdentityFile = "~/.ssh/lab.pub";
      IdentitiesOnly = "yes";
    };
  };
  home.file.".ssh/lab.pub".text = "${vars.keys.controller}\n";

  # Commits and GitHub need no 1Password prompt, so agents can work while you are away
  # (docs/decisions.md): git signs with the key file that opnix wrote, and reaches GitHub over
  # HTTPS with gh's token (home/git.nix), also where a remote or `gh repo clone` names SSH.
  programs.git.signing.key = osConfig.services.onepassword-secrets.secretPaths.gitSigningKey;
  programs.git.settings.url."https://github.com/".insteadOf = [
    "git@github.com:"
    "ssh://git@github.com/"
  ];
  # jj signs your own commits with the same key. It signs at each snapshot, so most jj commands
  # fail if the key file is missing (docs/secrets.md).
  programs.jujutsu.settings.signing = {
    behavior = "own";
    backend = "ssh";
    key = config.programs.git.signing.key;
  };

  programs.ghostty = {
    enable = true;
    package = null; # installed by the Homebrew cask
    settings = {
      bold-is-bright = true;
      font-family = "MonoLisa";
      font-size = 14;

      keybind = [
        "ctrl+a>r=reload_config"
        "f11=toggle_fullscreen"

        "ctrl+a>enter=new_split:auto"
        "ctrl+a>\\=new_split:right"
        "ctrl+a>-=new_split:down"
        "ctrl+a>shift+h=new_split:left"
        "ctrl+a>shift+j=new_split:down"
        "ctrl+a>shift+k=new_split:up"
        "ctrl+a>shift+l=new_split:right"
        "ctrl+a>m=toggle_split_zoom"
        "ctrl+a>e=equalize_splits"
        "ctrl+alt+h=goto_split:left"
        "ctrl+alt+j=goto_split:bottom"
        "ctrl+alt+k=goto_split:top"
        "ctrl+alt+l=goto_split:right"

        "ctrl+a>c=new_tab"
        "ctrl+a>h=previous_tab"
        "ctrl+a>l=next_tab"
        "ctrl+a>comma=move_tab:-1"
        "ctrl+a>period=move_tab:1"

        "ctrl+a>1=goto_tab:1"
        "ctrl+a>2=goto_tab:2"
        "ctrl+a>3=goto_tab:3"
        "ctrl+a>4=goto_tab:4"
        "ctrl+a>5=goto_tab:5"
        "ctrl+a>6=goto_tab:6"
        "ctrl+a>7=goto_tab:7"
        "ctrl+a>8=goto_tab:8"
        "ctrl+a>9=goto_tab:9"

        "ctrl+a>w=close_surface"

        "shift+enter=text:\\n"
      ];

      mouse-hide-while-typing = true;
      mouse-scroll-multiplier = 2;

      background-opacity = 0.96;
      cursor-invert-fg-bg = true;
      resize-overlay-position = "top-left";
      theme = "dark:tokyonight_moon,light:tokyonight_day";
      unfocused-split-opacity = 0.75;
      window-padding-balance = true;
      window-padding-x = 0;
      window-padding-y = 0;
      window-theme = "ghostty";
    };
  };
  xdg.configFile."ghostty/themes/tokyonight_moon".source = "${inputs.tokyonight}/extras/ghostty/tokyonight_moon";
  xdg.configFile."ghostty/themes/tokyonight_day".source = "${inputs.tokyonight}/extras/ghostty/tokyonight_day";

  xdg.configFile."wezterm" = {
    source = ./wezterm;
    recursive = true;
  };
  xdg.configFile."wezterm/colors/tokyonight_storm.toml".source = "${inputs.tokyonight}/extras/wezterm/tokyonight_storm.toml";
}
