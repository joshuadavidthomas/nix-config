# Every Mac: the account, the apps and the secrets. hosts/<name>/mac.json has the Mac's
# account and the apps that were on it before Homebrew; hosts/<name>/default.nix, if there is
# one, adds what only that Mac has.
{ config, lib, pkgs, vars, configName, ... }:
let
  mac = lib.importJSON ../../hosts/${configName}/mac.json;
  # Apps that were on this Mac before the bootstrap, such as the ones an employer's IT installs
  # and manages. bootstrap.sh finds them. Homebrew leaves these casks out on this Mac, so it
  # does not install, adopt, update or remove the apps; the other Macs get them as usual.
  preinstalled = mac.preinstalledCasks or [ ];

  # the Mac apps, as Homebrew casks (homebrew below)
  casks = [
    "1password" # updates itself; the first switch on a new Mac installs it
    "abue-ammar/tinycast/tinycast"
    "alt-tab"
    "anomalyco/tap/hex" # its settings: modules/darwin/hex.nix
    "blender"
    "chatgpt"
    "claude"
    "discord"
    "ghostty"
    "godot"
    "grok-bot"
    "helium-browser" # updates itself
    "karabiner-elements"
    "linear"
    "linearmouse"
    "lm-studio" # updates itself; its first launch installs lms to ~/.lmstudio/bin
    "monitorcontrol"
    "microsoft-teams"
    "moonlight" # the stream client for the Deck's Sunshine (docs/sunshine.md)
    "obsidian"
    "omniwm"
    "opencode-desktop"
    "orbstack"
    "slack"
    "steipete/tap/codexbar"
    "t3-code@nightly"
    "tailscale-app" # the standalone app; its own binary is the CLI (modules/darwin/tailscale.nix)
    "thaw" # the menu bar manager; its settings: modules/darwin/thaw.nix
    "utm" # Apple Virtualization / QEMU VMs (hosts/dev-vm, docs/new-dev-vm.md)
    "wezterm"
    "xtool-org/tap/xtool" # SwiftPM-driven iOS builds without the Xcode build system; needs Xcode for the SDK
    "zed"
  ];
in
{
  # a name that is not in casks is a typo, and Homebrew would still manage that app
  assertions = map
    (name: {
      assertion = lib.elem name casks;
      message = "hosts/${configName}/mac.json: preinstalledCasks: ${name} is not a cask in modules/darwin/default.nix";
    })
    preinstalled;

  nix.enable = false; # Determinate Nix manages the daemon; nix-darwin must not
  system.primaryUser = vars.user; # required for user-level options (Homebrew, defaults)
  programs.fish.enable = true;
  environment.shells = [ pkgs.fish ];

  # knownUsers lets nix-darwin set the login shell. For the existing account (uid 501 on each Mac)
  # activation only updates UserShell and PrimaryGroupID (20, unchanged); nix-darwin
  # refuses to delete the primary user or any uid <= 501.
  users.knownUsers = [ vars.user ];
  users.users.${vars.user} = {
    uid = 501;
    home = "/Users/${vars.user}";
    shell = pkgs.fish;
  };

  # installs op to /usr/local/bin, the only place the 1Password app integration accepts
  programs._1password = {
    enable = true;
  };

  # xcodegen finds its setting presets at ../share/xcodegen next to the path it was run by,
  # without following symlinks, so the per-user profile must link that directory too.
  # Without it, generated projects have no base settings (empty PRODUCT_NAME).
  environment.pathsToLink = [ "/share/xcodegen" ];

  # Homebrew stays reachable but after every Nix path, so it can't shadow Nix tools
  environment.systemPath = lib.mkAfter [
    "${config.homebrew.prefix}/bin"
    "${config.homebrew.prefix}/sbin"
    "${config.users.users.${vars.user}.home}/.lmstudio/bin" # lms, managed by LM Studio
    "${config.users.users.${vars.user}.home}/.magnitude/bin" # magnitude, linked by the Magnitude app
  ];

  # GUI apps stay in Homebrew; Nix owns the CLI. Homebrew itself comes from its own installer
  # (bootstrap.sh) and updates itself; Nix only declares what it installs.
  homebrew = {
    enable = true;
    onActivation.cleanup = "uninstall"; # anything not declared here gets removed
    # declared here means trusted: Homebrew refuses formulae from untrusted third-party taps
    taps = map (name: { inherit name; trusted = true; }) [
      "abue-ammar/tinycast"
      "anomalyco/tap"
      "antoniorodr/memo"
      "getsentry/tools"
      "steipete/tap"
      "xtool-org/tap"
      "yakitrak/yakitrak"
    ];
    # not in nixpkgs, or released too often to pin (like cf)
    brews = [
      "antoniorodr/memo/memo" # Apple Notes
      "getsentry/tools/sentry" # Sentry CLI v4 (`sentry`), for app dSYM uploads; nixpkgs still has 2.x
      "mole" # Mac cleanup and disk analysis; nixpkgs' mole is a different tool
      "steipete/tap/gifgrep"
      "steipete/tap/remindctl" # Apple Reminders
      "steipete/tap/sag"
      "summarize"
      "yakitrak/yakitrak/notesmd-cli" # Obsidian; renamed from obsidian-cli upstream
    ];
    casks = lib.subtractLists preinstalled casks;
  };

  # Keep /Applications/Xcode.app symlinked to the active xcodes-managed Xcode, select it if
  # xcode-select still points at CommandLineTools, accept the license (Homebrew refuses to run
  # until it's accepted), and fetch the Metal Toolchain. Runs before the Homebrew step.
  system.activationScripts.preActivation.text = ''
    dev_dir=$(/usr/bin/xcode-select -p 2>/dev/null || true)
    xcode_app=""
    case "$dev_dir" in
      *.app/Contents/Developer)
        if [ -d "$dev_dir" ]; then
          xcode_app=''${dev_dir%/Contents/Developer}
        fi
        ;;
    esac
    if [ -z "$xcode_app" ]; then
      if [ -d /Applications/Xcode.app/Contents/Developer ]; then
        xcode_app=/Applications/Xcode.app
      else
        for app in /Applications/Xcode-*.app; do
          if [ -d "$app/Contents/Developer" ]; then
            xcode_app=$app
          fi
        done
      fi
    fi
    if [ -n "$xcode_app" ]; then
      # Keep /Applications/Xcode.app pointing at the active Xcode bundle for tools that hardcode
      # it, without touching a real (non-symlink) App Store install.
      if [ "$xcode_app" != "/Applications/Xcode.app" ] && { [ ! -e /Applications/Xcode.app ] || [ -L /Applications/Xcode.app ]; }; then
        ln -sfn "$xcode_app" /Applications/Xcode.app
      fi
      # Switch off CommandLineTools if an Xcode bundle is present but not selected yet.
      case "$dev_dir" in
        *.app/Contents/Developer)
          if [ ! -d "$dev_dir" ]; then
            /usr/bin/xcode-select -s "$xcode_app/Contents/Developer" || echo "warning: could not select $xcode_app" >&2
          fi
          ;;
        *)
          /usr/bin/xcode-select -s "$xcode_app/Contents/Developer" || echo "warning: could not select $xcode_app" >&2
          ;;
      esac
      if ! /usr/bin/xcodebuild -license check >/dev/null 2>&1; then
        echo "accepting the Xcode license..." >&2
        /usr/bin/xcodebuild -license accept || echo "warning: could not accept the Xcode license" >&2
      fi
      # Xcode 26+ ships the Metal shader compiler as a separate download, which GPUI builds need.
      # A new Xcode can need it again. It's about 850 MB, so only fetch it when it's missing.
      if ! /usr/bin/xcodebuild -showComponent MetalToolchain 2>/dev/null | grep -q 'Status: installed'; then
        echo "downloading the Xcode Metal Toolchain..." >&2
        /usr/bin/xcodebuild -downloadComponent MetalToolchain || echo "warning: could not download the Metal Toolchain" >&2
      fi
    fi
  '';

  # Determinate Nix owns /etc/nix/nix.conf and includes /etc/nix/nix.custom.conf. Ensure
  # min-free/max-free are present there so Nix auto-collects dead paths if a build runs low
  # on disk space, without overwriting anything the installer wrote. Also make the account a
  # trusted user, so the daemon accepts the user-level netrc-file for Rex's flake input
  # (modules/darwin/rex.nix, docs/rex.md) instead of warning at every command. A system-level
  # netrc-file would not do: Determinate's nix.conf sets its own after the include.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    nix_custom="/etc/nix/nix.custom.conf"
    if [ -d /etc/nix ]; then
      touch "$nix_custom"
      trusted='trusted-users = root ${vars.user}'
      if ! grep -qxF "$trusted" "$nix_custom"; then
        sed -i "" '/^trusted-users[[:space:]]*=/d' "$nix_custom"
        printf '\n%s\n' "$trusted" >> "$nix_custom"
        /bin/launchctl kickstart -k system/systems.determinate.nix-daemon || true
      fi
      if ! grep -q '^min-free[[:space:]]*=' "$nix_custom"; then
        printf '\n# Auto-GC dead store paths during builds when free space drops below 10 GiB\nmin-free = 10737418240\n' >> "$nix_custom"
      fi
      if ! grep -q '^max-free[[:space:]]*=' "$nix_custom"; then
        printf 'max-free = 21474836480\n' >> "$nix_custom"
      fi
    fi
  '';

  # Determinate Nix disables nix-darwin's nix.gc option (nix.enable = false), so prune old
  # system generations weekly via launchd, keeping the latest 5 for rollback.
  launchd.daemons.nix-gc = {
    serviceConfig = {
      ProgramArguments = [
        "${pkgs.writeShellScript "nix-gc" ''
          set -eu
          /nix/var/nix/profiles/default/bin/nix-env \
            --profile /nix/var/nix/profiles/system \
            --delete-generations +5
          /nix/var/nix/profiles/default/bin/nix-store --gc
        ''}"
      ];
      StartCalendarInterval = [
        {
          Weekday = 0; # Sunday
          Hour = 3;
          Minute = 30;
        }
      ];
      LowPriorityIO = true;
      Nice = 10;
      StandardOutPath = "/var/log/nix-gc.log";
      StandardErrorPath = "/var/log/nix-gc.log";
    };
  };

  # macOS settings, from the Mac mini. The keyboard shortcuts are in home.nix.
  system.defaults = {
    dock.autohide = true;
    NSGlobalDomain = {
      AppleInterfaceStyle = "Dark";
      "com.apple.swipescrolldirection" = false; # natural scrolling off
      "com.apple.sound.beep.volume" = 0.0; # alert sounds muted
    };
    finder = {
      AppleShowAllFiles = true;
      FXPreferredViewStyle = "clmv"; # column view
      FXRemoveOldTrashItems = true; # empty the Trash after 30 days
    };
    WindowManager = {
      EnableTiledWindowMargins = false;
      HideDesktop = true; # no desktop items, except in Stage Manager
    };
    CustomUserPreferences = {
      NSGlobalDomain."com.apple.sound.uiaudio.enabled" = 0; # no user interface sound effects
      # no .DS_Store files on network shares and USB drives
      "com.apple.desktopservices" = {
        DSDontWriteNetworkStores = true;
        DSDontWriteUSBStores = true;
      };
    };
  };

  # Caps Lock is Escape, on every keyboard
  system.keyboard = {
    enableKeyMapping = true;
    remapCapsLockToEscape = true;
  };

  # the fonts that are free; they go to /Library/Fonts/Nix Fonts
  fonts.packages = [ pkgs.allo ];

  # MonoLisa is licensed, so it's kept in 1Password, not in the repo. macOS ignores symlinked
  # fonts, so opnix writes the files straight into ~/Library/Fonts.
  # you read /etc/opnix-token to give it to a lab box at install (docs/new-lab-box.md)
  services.onepassword-secrets.users = [ vars.user ];

  services.onepassword-secrets.secrets =
    let
      font = item: file: {
        reference = "op://dotfiles/${item}/${file}";
        kind = "file";
        path = "${config.users.users.${vars.user}.home}/Library/Fonts/${file}";
        owner = vars.user;
        group = "staff";
        mode = "0644";
      };
    in
    {
      monolisaNormal = font "MonoLisa Normal" "MonoLisaNormal.ttf";
      monolisaItalic = font "MonoLisa Italic" "MonoLisaItalic.ttf";
      monolisaVariableNormal = font "MonoLisa Variable Normal" "MonoLisaVariableNormal.ttf";
      monolisaVariableItalic = font "MonoLisa Variable Italic" "MonoLisaVariableItalic.ttf";

      # pkgs.superlogical.com's token, for Rex's flake input: `nix flake check` and
      # `nix flake update` here fetch it (docs/rex.md). home.nix makes it a netrc.
      rexToken = {
        reference = "op://dotfiles/Rex packages/password";
        path = "${config.users.users.${vars.user}.home}/Library/Application Support/opnix/rexToken";
        owner = vars.user;
        group = "staff";
      };

      # Signs commits without a 1Password prompt; the Macs' own key, not the lab boxes'
      # (docs/decisions.md). home.nix points git at it.
      gitSigningKey = {
        reference = "op://dotfiles/Mac signing key/private key?ssh-format=openssh";
        path = "${config.users.users.${vars.user}.home}/Library/Application Support/opnix/gitSigningKey";
        owner = vars.user;
        group = "staff";
      };
    }
    # The tokens of Tinycast's extensions (modules/darwin/tinycast.nix).
    // lib.mapAttrs
      (name: field: {
        reference = "op://dotfiles/Tinycast extensions/${field}";
        path = "${config.users.users.${vars.user}.home}/Library/Application Support/opnix/${name}";
        owner = vars.user;
        group = "staff";
      })
      {
        tinycastGithubToken = "github-token";
        tinycastKagiSessionLink = "kagi-session-link";
        tinycastKagiApiKey = "kagi-api-key";
      };

  home-manager.users.${vars.user}.imports = [ ./home.nix ];

  system.stateVersion = 6; # nix-darwin's value for new installs; never bump
}
