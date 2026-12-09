# Local aarch64-linux NixOS desktop VM for UTM (QEMU with Apple Hypervisor + VirGL 3D
# acceleration via virtio-gpu-gl-pci), running Niri with 1Password, Rex, Zed, and Chromium
# (docs/new-dev-vm.md).
{ config, lib, modulesPath, pkgs, vars, ... }:
let
  homeDir = "/home/${vars.user}";

  # MonoLisa is licensed, so it lives in 1Password (modules/darwin/default.nix). opnix writes
  # the files into ~/.local/share/fonts where fontconfig scans them for Niri, Foot, Zed, etc.
  fontSecret = item: file: {
    reference = "op://dotfiles/${item}/${file}";
    kind = "file";
    path = "${homeDir}/.local/share/fonts/${file}";
    owner = vars.user;
    group = "users";
    mode = "0644";
  };
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ../../modules/nixos/single-disk.nix
    ./hardware-configuration.nix
  ];

  # UTM QEMU aarch64 exposes the virtual disk as /dev/vda (VirtIO).
  disko.devices.disk.main.device = "/dev/vda";

  networking.hostName = "dev-vm";
  networking.networkmanager.enable = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Compressed in-memory swap so large builds slow down instead of OOM-killing the compositor.
  zramSwap.enable = true;

  nix.settings.trusted-users = [ "root" vars.user ];
  nix.gc = {
    automatic = true;
    options = "--delete-older-than 30d";
  };

  # Run x86_64-linux binaries and Nix builds via QEMU user-mode binfmt inside the ARM64 VM.
  boot.binfmt.emulatedSystems = [ "x86_64-linux" ];

  # Hardware 3D (Mesa VirGL / EGL for Niri on virtio-gpu-gl-pci) and UTM QEMU/SPICE guest tools.
  hardware.graphics.enable = true;
  services.qemuGuest.enable = true;
  services.spice-vdagentd.enable = true;

  virtualisation.docker.enable = true;

  users.users.${vars.user} = {
    extraGroups = [ "networkmanager" "docker" "video" ];
    openssh.authorizedKeys.keys = [ vars.keys.controller ];
    # Keep user services such as the local Rex server running across graphical logouts.
    linger = true;
  };
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # Wayland desktop: Niri scrollable-tiling compositor, auto-logged in behind macOS's own lock.
  programs.niri.enable = true;
  services.greetd = {
    enable = true;
    settings = {
      default_session = {
        command = "${lib.getExe pkgs.tuigreet} --time --remember --cmd niri-session";
        user = "greeter";
      };
      initial_session = {
        command = "niri-session";
        user = vars.user;
      };
    };
  };

  security.polkit.enable = true;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  # Run Electron/Chromium apps (1Password, Chromium) natively on Wayland inside Niri.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # 1Password desktop app, CLI, SSH agent, and Chromium browser integration.
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ vars.user ];
  };
  environment.etc."1password/custom_allowed_browsers" = {
    text = "chromium\n";
    mode = "0755";
  };

  fonts.packages = [
    pkgs.allo
    pkgs.noto-fonts
    pkgs.noto-fonts-color-emoji
    pkgs.nerd-fonts.symbols-only
  ];

  # Ensure ~/.local/share/fonts exists and is user-owned before opnix writes MonoLisa there.
  systemd.tmpfiles.rules = [
    "d ${homeDir}/.local 0755 ${vars.user} users -"
    "d ${homeDir}/.local/share 0755 ${vars.user} users -"
    "d ${homeDir}/.local/share/fonts 0755 ${vars.user} users -"
  ];

  # opnix fetches MonoLisa plus the GitHub and Rex tokens needed to evaluate this flake
  # (yonder is private, and pkgs.superlogical.com asks for a login; docs/secrets.md).
  services.onepassword-secrets.secrets = {
    monolisaNormal = fontSecret "MonoLisa Normal" "MonoLisaNormal.ttf";
    monolisaItalic = fontSecret "MonoLisa Italic" "MonoLisaItalic.ttf";
    monolisaVariableNormal = fontSecret "MonoLisa Variable Normal" "MonoLisaVariableNormal.ttf";
    monolisaVariableItalic = fontSecret "MonoLisa Variable Italic" "MonoLisaVariableItalic.ttf";
    githubToken.reference = "op://dotfiles/Lab GitHub token/password";
    rexToken.reference = "op://dotfiles/Rex packages/password";
  };

  nix.settings.netrc-file = "/var/lib/nix-credentials/netrc";
  nix.extraOptions = "!include /var/lib/nix-credentials/access-tokens.conf"; # skipped while missing
  systemd.services.nix-credentials = {
    wantedBy = [ "multi-user.target" ];
    wants = [ "opnix-secrets.service" ];
    after = [ "opnix-secrets.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Group = "wheel";
      StateDirectory = "nix-credentials";
      StateDirectoryMode = "0750";
      UMask = "0027";
    };
    script = let
      inherit (config.services.onepassword-secrets) secretPaths;
    in ''
      write() {
        [ -s "$2" ] || return 0
        printf "$3" "$(cat "$2")" > "$STATE_DIRECTORY/$1.tmp"
        mv "$STATE_DIRECTORY/$1.tmp" "$STATE_DIRECTORY/$1"
      }
      write access-tokens.conf ${secretPaths.githubToken} 'access-tokens = github.com=%s\n'
      write netrc ${secretPaths.rexToken} 'machine pkgs.superlogical.com login rex password %s\n'
    '';
  };
  systemd.paths.nix-credentials = {
    wantedBy = [ "paths.target" ];
    pathConfig.PathChanged = with config.services.onepassword-secrets.secretPaths; [ githubToken rexToken ];
    pathConfig.Unit = "nix-credentials-restart.service";
  };
  systemd.services.nix-credentials-restart = {
    serviceConfig.Type = "oneshot";
    script = "systemctl restart nix-credentials.service";
  };

  # Refresh fontconfig when opnix writes or updates the MonoLisa font files.
  systemd.paths.monolisa-font-cache = {
    wantedBy = [ "paths.target" ];
    pathConfig = {
      PathChanged = "${homeDir}/.local/share/fonts/MonoLisaVariableNormal.ttf";
      Unit = "monolisa-font-cache.service";
    };
  };
  systemd.services.monolisa-font-cache = {
    serviceConfig = {
      Type = "oneshot";
      User = vars.user;
    };
    script = "${lib.getExe' pkgs.fontconfig "fc-cache"} -f ${homeDir}/.local/share/fonts";
  };

  home-manager.users.${vars.user}.imports = [ ./home.nix ];

  # Set at install; never bump.
  system.stateVersion = "26.11";
}
