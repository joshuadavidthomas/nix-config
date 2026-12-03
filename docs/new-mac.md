# Set up a new Mac

One procedure for every Mac: a new personal Mac, a Mac that you set up again, and a Mac that
an employer set up. You need only the Mac that you set up. For a new Mac, the bootstrap adds
the Mac to the repo and pushes the change.

## What you need

- A Mac with Apple Silicon
- Your 1Password account
- Your Apple Account (used by `xcodes` to install Xcode, and by iCloud if you want Apple Notes and Reminders)

## 1. Prepare macOS

Do [A new Mac](#a-new-mac) or [A Mac that is already set up](#a-mac-that-is-already-set-up).
Both give you the account, its password and Touch ID, the Apple Account, FileVault, and the
software updates.

### A new Mac

Setup Assistant starts when you turn on the Mac.

1. Select your language, region and Wi-Fi network.
2. On the Migration Assistant screen, select **Not Now**. The bootstrap installs the apps and
   settings. Copy the files that you need from the old Mac after setup.
3. Sign in with your Apple Account.
4. Create the user account, with a password. Make it the first account on the Mac (uid 501).
   - Full name: `Josh Thomas`
   - Account name: `josh`
5. Turn on FileVault when Setup Assistant asks.
6. If the Mac has Touch ID, add your fingerprint when Setup Assistant asks. 1Password uses
   Touch ID to approve the CLI and the SSH agent.
7. Complete the other Setup Assistant screens.
8. Open System Settings > General > Software Update and install all updates. Restart if
   macOS asks.

### A Mac that is already set up

1. Log in to the account that you will use. The bootstrap uses its name.

   Do not rename an account that the employer manages. If this command shows
   `"registrationCompleted" : true`, the company login (Platform SSO) is tied to the account
   name, and a rename can stop it:

   ```sh
   app-sso platform -s | grep '"registrationCompleted"'
   ```

2. Make sure that the account is an administrator. The bootstrap uses `sudo`. If the account
   is a standard user, ask IT for administrator access.
3. Open System Settings > Touch ID & Password, and do both of these:
   - If IT set the password, change it to your own. Do this before you sign in to iCloud:
     iCloud uses the login password to protect saved passwords and other encrypted data.
     After a later change, macOS can ask for the old password once. Find out first if the
     company login owns the password:

     ```sh
     app-sso platform -s | grep '"loginType"'
     ```

     It shows one line for the device and one for the user, with the same value.

     - `"loginType" : "POLoginTypeUserSecureEnclaveKey …"`, or no output: the login
       password is the Mac's own. Platform SSO uses a key in the Secure Enclave, not the
       password. Next to **Password**, select **Change**. macOS also changes the login
       keychain and FileVault password.
     - `"loginType" : "POLoginTypePassword …"`: Platform SSO syncs the login password with
       your company password. Change the company password in the company's account portal.
       At the next login, macOS asks for the new password and updates the Mac. Do not change
       the password here: the next sync replaces it.
   - If the Mac has Touch ID and no fingerprint, select **Add Fingerprint**. 1Password uses
     Touch ID to approve the CLI and the SSH agent.
4. Sign in with your Apple Account, if it is not signed in. Sign in to iCloud in System
   Settings if you want `memo` and `remindctl` to work with Apple Notes and Reminders;
   otherwise signing in to the App Store only (or skipping iCloud) is fine.

5. Make sure that FileVault is on, in System Settings > Privacy & Security > FileVault. On a
   Mac that an employer manages, it usually is.
6. Install all software updates.

Apps that IT installed stay IT's. The bootstrap finds them, and Homebrew does not install,
adopt, update or remove them on this Mac.

## 2. Run the bootstrap

1. Select the Mac's name. The repo knows each Mac by a name, the directory
   `hosts/<name>/` (see [How the repo knows a Mac](#how-the-repo-knows-a-mac)).
   - A Mac that is already in the repo, such as the work MacBook: use its name. The Macs are
     the directories in [`hosts/`](https://github.com/joshuadavidthomas/nix-config/tree/main/hosts)
     that have a `mac.json`, for example `mac-mini` and `work-macbook`.
   - A new Mac: select a new name, of lowercase letters, digits and `-`, such as
     `macbook-air`. The bootstrap adds the Mac to the repo with this name.
2. Give your terminal app Full Disk Access: open System Settings > Privacy & Security >
   Full Disk Access, and turn it on for the terminal, such as Terminal in Applications >
   Utilities. Quit the terminal (Cmd-Q) and open it again. Without this, macOS keeps the
   terminal out of 1Password's data, and the bootstrap cannot read the opnix token.
3. Open Terminal, and run the bootstrap with the name in place of `<name>`:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/joshuadavidthomas/nix-config/main/bootstrap.sh | sh -s -- <name>
   ```

4. Enter your login password each time the bootstrap asks. It installs Nix and Homebrew.
5. When the bootstrap asks you to log in to GitHub, press Enter and approve the code in the
   browser.
6. Wait. The bootstrap clones the repo to `~/.nix-config`. For a new name, it adds the Mac to
   the repo, with your account. Then it finds the apps that are already on the Mac and does
   the first switch. On a Mac with Microsoft Defender, the first switch can be slow:
   Defender scans each file that Nix writes to `/nix/store`.
7. When the bootstrap shows `In the 1Password app:`, it opens 1Password and waits. In the
   app, sign in to your own account. If the app is already signed in to a company account,
   add yours.
8. In 1Password, turn on Settings > Developer > Integrate with 1Password CLI.
9. Press Enter in Terminal, then approve the prompt with Touch ID, or with your password on a
   Mac without Touch ID. The bootstrap copies the opnix token from 1Password. If 1Password
   still does not give the token, the bootstrap shows the error and asks again.
10. If no Xcode is in `/Applications` yet, the bootstrap runs `xcodes` to install the latest
    release. Enter your Apple Account email, password and 2FA code when prompted. The second
    switch then symlinks `/Applications/Xcode.app` to the active Xcode bundle, accepts the
    license and downloads the Metal Toolchain.
11. When the bootstrap shows `Logging in to Tailscale`, it opens Tailscale. Allow the system
    extension and the VPN configuration, in Tailscale and in System Settings if macOS asks.
    Press Enter, open the link that Tailscale shows, and log in. On a Mac that an employer
    manages, a profile can block the extension; then only IT can allow it.
12. When the bootstrap asks, turn on Settings > Developer > Use the SSH agent in 1Password.
    Then, if the bootstrap changed `hosts/<name>`, it commits and pushes the change.
13. Open a new terminal. From now on, `rebuild` applies changes.
14. Tinycast starts after the second switch. Command-Space opens it; the switch turns off
    Spotlight's shortcut. The switch also installs Tinycast's extensions from the Raycast
    Store, with their preferences and the GitHub and Kagi tokens from 1Password. Complete its
    onboarding, and give it the access that it asks for. Sign in to Linear in Tinycast.
15. Helium is the default browser: when macOS asks during the switch, keep Helium. Open
    Helium and complete its onboarding; choose Kagi as the search engine. The switch already
    installed its extensions and set its layout and theme. Helium asks once to enable
    each extension: enable them, and sign in to each.
16. Hex, Thaw and Amp start after the switch, and at each login. Complete Hex's
    onboarding and give each app the access that it asks for. Then run `rebuild` again: it
    applies Hex's settings, which Hex creates at its first launch.
17. Open Rex and complete its onboarding. The switch already installed Rex's agent skill.
    Give Rex the access that it asks for.

You can run the bootstrap again at any time, with the same name. Each step skips what is
already done.

## How the repo knows a Mac

Each Mac is a directory `hosts/<name>/`:

- `mac.json`: the account name, and `preinstalledCasks`, the apps that were on the Mac
  before Homebrew. Homebrew leaves these apps alone on this Mac. `name`, if it is there, is
  the Mac's name on the tailnet, in Tailscale and in Rex; without it, the name is
  `<name>`. `icon`, if it is there, is the SF Symbol that the other Macs' Rex shows for this
  Mac; without it, `laptopcomputer`. The bootstrap writes this
  file. `flake.nix` makes a configuration for each `hosts/<name>/` that has one.
- `default.nix`, if the Mac has one: what only that Mac has, such as micro-hunter's services
  on the Mac mini.

Every Mac gets `modules/darwin`: the tools, the apps, the secrets, `rebuild`, `xcodes` (which
installs Xcode on the first bootstrap or `rebuild` if missing, while activation keeps
`/Applications/Xcode.app` symlinked to the active bundle), weekly Nix garbage
collection (`org.nixos.nix-gc`, keeping the latest 5 system generations), and `min-free`/`max-free`
thresholds and the account as a trusted user in `/etc/nix/nix.custom.conf`. The apps
include Mole's `mo` CLI for cleanup and disk analysis; preview cleanup with
`mo clean --dry-run` before removing anything. On the Mac mini, `hosts/mac-mini/default.nix` also
points `OLLAMA_MODELS` at `/Volumes/Data/Models/ollama` on the external NVMe dock.

To change what the bootstrap recorded, edit `hosts/<name>/mac.json`, then `rebuild`:

- To let Homebrew manage an app from `preinstalledCasks`, remove the cask from the list,
  delete the app from `/Applications`, and `rebuild`. Homebrew installs its own copy.
- To keep an app that IT installed later away from Homebrew, add its cask to the list.

## If it stops

| What you see | Cause | Action |
| --- | --- | --- |
| `hosts/… is for the account …, but you are logged in as …` | The name is a Mac with another account | Log in to that account, or give this Mac another name |
| `hosts/… is not a Mac` | The name is a machine that is not a Mac, such as `lab-1` | Give this Mac another name |
| `macOS does not let this terminal read 1Password's data` | The terminal has no Full Disk Access | Do step 2 of [Run the bootstrap](#2-run-the-bootstrap) |
| `In the 1Password app:` comes back after you press Enter | 1Password is locked, signed out, or the CLI integration is off, or you did not approve the prompt | Do steps 7 to 9 of [Run the bootstrap](#2-run-the-bootstrap) |
| `1Password did not give the token:` | 1Password is ready, but the item is not there | Read the error. The token is the item "Service Account Auth Token: dotfiles" in the Private vault of your account. |
| `The bootstrap stopped at: …` | A step failed | Read the error above it. Fix it and run the bootstrap again. |
| `HTTP error 404` for a `github.com/…/archive/…` URL | The GitHub login is missing or expired | Run `gh auth login`, then the bootstrap again |
| `opnix fetched nothing in 2 minutes` | The token is wrong, or the Mac is offline | Read `/var/log/opnix-secrets.log`. To copy the token again, run `sudo rm /etc/opnix-token` and the bootstrap. |
| `The push failed` | `main` changed in a way that does not rebase, or the network is down | Push from `~/.nix-config` |
| `preinstalledCasks: … is not a cask in modules/darwin/default.nix` | A name in `mac.json` is not in `casks` | Correct the name. Use the name in `casks`, with its tap. |
| `existing user '…' has unexpected uid` | The account is not uid 501 | No action. The login shell stays as it was; everything else applies. |
| `config contains the wrong home directory for …` | The home folder is not `/Users/<account name>` | The configuration does not support this |
| `darwin-rebuild: command not found` | The terminal started before the first apply | Open a new terminal |
| `$HOME ('/Users/…') is not owned by you` | `sudo` without `-H` | Use `sudo -H` |
| `You have not agreed to the Xcode license` | Xcode was installed or updated | Apply again |
| `missing Metal Toolchain` when a GPUI app builds | Xcode was installed or updated | Apply again; it downloads the toolchain |
| `No "base" settings found` from xcodegen | The user profile does not link `share/xcodegen` | Add it to `environment.pathsToLink` in `modules/darwin/default.nix`. Apply again. |
| `Refusing to load formula … from untrusted tap` | The tap is not in `taps` | Add the tap to `taps` in `modules/darwin/default.nix` |
| `reddit-proxy.joshthomas.dev` returns 530 | The `micro-hunter-tunnel` daemon on the Mac mini is down | `sudo launchctl print system/org.nixos.micro-hunter-tunnel`, and `~/Library/Application Support/micro-hunter/tunnel.log` |
