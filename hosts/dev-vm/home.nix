# Home-manager configuration for dev-vm: Niri desktop tools, Rex, 1Password SSH agent and
# signing, Chromium, Zed, and Foot (a native 2D Wayland terminal that stays fast under UTM's
# Apple Virtualization virtio-gpu without needing OpenGL).
{ config, inputs, lib, pkgs, vars, ... }:
{
  imports = [
    inputs.rex.homeManagerModules.default
  ];

  # Rex CLI, terminfo, SSH guard, and personal local Rex server (docs/rex.md).
  # Note: Rex does not ship a native Linux GUI client yet; use `rex` inside Foot or connect
  # via Rex's web client / Rex for Mac.
  programs.rex.enable = true;
  services.rex.enable = true;

  home.packages = [
    pkgs.chromium
    pkgs.grim
    pkgs.libnotify
    pkgs.polkit_gnome
    pkgs.slurp
    pkgs.swaybg
    pkgs.swaylock
    pkgs.wl-clipboard
    pkgs.xdg-utils
    pkgs.xwayland-satellite
    pkgs.zed-editor

    # Apply ~/.nix-config; extra arguments pass through (e.g. `rebuild --rollback`).
    # If /etc/opnix-token is missing, pulls it from 1Password CLI when unlocked.
    (pkgs.writeShellScriptBin "rebuild" ''
      if ! sudo test -s /etc/opnix-token; then
        if token=$(op ${lib.escapeShellArgs vars.opnixTokenArgs} 2>/dev/null) && [ -n "$token" ]; then
          printf '%s\n' "$token" | sudo sh -c 'umask 077; cat > /etc/opnix-token'
          sudo systemctl restart opnix-secrets 2>/dev/null || true
        else
          echo "rebuild: couldn't read /etc/opnix-token from 1Password; secrets won't update" >&2
        fi
      fi
      exec sudo nixos-rebuild switch --flake "$HOME/.nix-config#dev-vm" "$@"
    '')
  ];

  home.sessionVariables = {
    BROWSER = "chromium";
    TERMINAL = "foot";
    SSH_AUTH_SOCK = "${config.home.homeDirectory}/.1password/agent.sock";
  };

  # 1Password SSH agent + host entries matching modules/darwin/home.nix.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings."*".IdentityAgent = "~/.1password/agent.sock";
    settings."lab-*" = {
      User = vars.user;
      IdentityFile = "~/.ssh/lab.pub";
      IdentitiesOnly = "yes";
    };
    settings."*.internal" = {
      User = "agent";
      IdentityFile = "~/.ssh/lab.pub";
      IdentitiesOnly = "yes";
    };
  };
  home.file.".ssh/lab.pub".text = "${vars.keys.controller}\n";

  programs.git.signing.signer = lib.getExe' pkgs._1password-gui "op-ssh-sign";
  programs.gh.settings.browser = "chromium";

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = "chromium-browser.desktop";
      "x-scheme-handler/http" = "chromium-browser.desktop";
      "x-scheme-handler/https" = "chromium-browser.desktop";
      "x-scheme-handler/about" = "chromium-browser.desktop";
      "x-scheme-handler/unknown" = "chromium-browser.desktop";
    };
  };

  xdg.configFile."niri/config.kdl".source = ./niri.kdl;

  home.pointerCursor = {
    enable = true;
    package = pkgs.adwaita-icon-theme;
    name = "Adwaita";
    size = 24;
    gtk.enable = true;
    x11.enable = true;
  };

  # Foot: pure-Wayland 2D terminal (TokyoNight Moon + MonoLisa), snappy under Apple Virt.
  programs.foot = {
    enable = true;
    settings = {
      main = {
        shell = "${pkgs.fish}/bin/fish";
        font = "MonoLisa Variable:size=12,MonoLisa:size=12,Symbols Nerd Font Mono:size=12";
        pad = "6x6";
      };
      mouse = {
        hide-when-typing = "yes";
      };
      colors-dark = {
        alpha = "0.96";
        foreground = "c8d3f5";
        background = "222436";
        selection-foreground = "c8d3f5";
        selection-background = "2d3f76";
        regular0 = "1b1d2b";
        regular1 = "ff757f";
        regular2 = "c3e88d";
        regular3 = "ffc777";
        regular4 = "82aaff";
        regular5 = "c099ff";
        regular6 = "86e1fc";
        regular7 = "828bb8";
        bright0 = "444a73";
        bright1 = "ff8d94";
        bright2 = "c7fb6d";
        bright3 = "ffd8ab";
        bright4 = "9ab8ff";
        bright5 = "caabff";
        bright6 = "b2ebff";
        bright7 = "c8d3f5";
      };
    };
  };

  # App launcher (Mod+Space / Mod+D), styled TokyoNight Moon.
  programs.fuzzel = {
    enable = true;
    settings = {
      main = {
        font = "MonoLisa Variable:size=12";
        terminal = "${lib.getExe pkgs.foot}";
        prompt = "> ";
        width = 45;
        horizontal-pad = 16;
        vertical-pad = 12;
        inner-pad = 8;
      };
      colors = {
        background = "222436f2";
        text = "c8d3f5ff";
        prompt = "82aaffff";
        input = "c8d3f5ff";
        match = "86e1fcff";
        selection = "2d3f76ff";
        selection-text = "c8d3f5ff";
        selection-match = "86e1fcff";
        border = "82aaffff";
      };
      border = {
        width = 2;
        radius = 8;
      };
    };
  };

  # Minimal TokyoNight Moon top bar for Niri.
  programs.waybar = {
    enable = true;
    settings.mainBar = {
      layer = "top";
      position = "top";
      height = 30;
      spacing = 8;
      modules-left = [ "niri/workspaces" "niri/window" ];
      modules-center = [ "clock" ];
      modules-right = [ "cpu" "memory" "network" "pulseaudio" "tray" ];

      "niri/workspaces" = {
        format = "{index}";
      };
      "niri/window" = {
        max-length = 60;
      };
      clock = {
        format = "{:%a %b %d  %H:%M}";
      };
      cpu = {
        format = "CPU {usage}%";
      };
      memory = {
        format = "MEM {percentage}%";
      };
      network = {
        format-ethernet = "ETH";
        format-wifi = "{essid}";
        format-disconnected = "OFFLINE";
      };
      pulseaudio = {
        format = "VOL {volume}%";
        format-muted = "MUTED";
      };
      tray = {
        spacing = 8;
      };
    };
    style = ''
      * {
        font-family: "MonoLisa Variable", "MonoLisa", "Symbols Nerd Font Mono", monospace;
        font-size: 12px;
        border: none;
        border-radius: 0;
        min-height: 0;
      }

      window#waybar {
        background-color: #1e2030;
        color: #c8d3f5;
        border-bottom: 1px solid #3b4261;
      }

      #workspaces button {
        padding: 0 8px;
        color: #828bb8;
        background: transparent;
      }

      #workspaces button.active {
        color: #82aaff;
        border-bottom: 2px solid #82aaff;
      }

      #window, #clock, #cpu, #memory, #network, #pulseaudio, #tray {
        padding: 0 8px;
      }

      #clock {
        color: #c8d3f5;
        font-weight: 600;
      }
    '';
  };

  # Wayland notifications (TokyoNight Moon).
  services.mako = {
    enable = true;
    settings = {
      font = "MonoLisa Variable 11";
      background-color = "#222436";
      text-color = "#c8d3f5";
      border-color = "#82aaff";
      border-size = 2;
      border-radius = 8;
      default-timeout = 5000;
    };
  };
}
