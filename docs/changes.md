# Changes

## Where a change goes

| To add or change | Edit |
| --- | --- |
| A command-line tool or language, on all machines | `home.packages` in `home/default.nix` |
| A tool that is already configured | The file in `home/` that configures it |
| A coding agent, or its settings and hooks | `home/agents.nix` |
| A tool that releases too often to pin, such as cf | The npm installs in `home/agents.nix` |
| A tool or setting on every Mac | `modules/darwin/home.nix` |
| Something that only one Mac has, such as a service | `hosts/<name>/default.nix` |
| A Mac's account, or the apps that Homebrew leaves alone on it | `hosts/<name>/mac.json` |
| Helium: its extensions or settings, or the default browser | `modules/darwin/helium.nix` |
| Rex for Mac: its themes or settings | `modules/darwin/rex.nix` |
| The Rex servers on the tailnet, for Rex for Mac and `rex -S` | `lib/rex-servers.nix` |
| Rex's skill and session hook in the coding agents | `home/agents.nix` (`rexSkill`) |
| Tailscale's settings on the Macs | `modules/darwin/tailscale.nix` |
| Tinycast's settings, hotkeys and extensions. The extensions' tokens are in the 1Password item "Tinycast extensions" | `modules/darwin/tinycast.nix` |
| Hex's settings | `modules/darwin/hex-settings.json` |
| Thaw's settings | `modules/darwin/thaw.nix` |
| The apps that start at login | `modules/darwin/login-items.nix` |
| A macOS keyboard shortcut that is off, such as Spotlight's Command-Space | `modules/darwin/shortcuts.nix` |
| A Mac app without a Homebrew cask that updates itself from a feed, such as Amp | `modules/darwin/feed-apps.nix` |
| A Mac app | `homebrew.casks` in `modules/darwin/default.nix` |
| A Homebrew formula that nixpkgs lacks or trails, such as Sentry's CLI | `homebrew.brews` and `taps` in `modules/darwin/default.nix` |
| A free font on the Macs, such as Allo. A licensed font, such as MonoLisa, is a secret | `fonts.packages` in `modules/darwin/default.nix` |
| A macOS setting, or a key mapping | `system.defaults` or `system.keyboard` in `modules/darwin/default.nix` |
| A work setting | `hosts/work-wsl/home.nix`. A system setting goes in `hosts/work-wsl/default.nix`. |
| The local UTM Niri VM (`dev-vm`) | `hosts/dev-vm/default.nix`, `hosts/dev-vm/home.nix`, and `hosts/dev-vm/niri.kdl` |
| A system setting on all NixOS machines | `modules/nixos/default.nix` |
| A setting on all lab boxes | `modules/nixos/server.nix` |
| A setting on one lab box | `hosts/lab-N/default.nix` |
| A value that more than one machine uses: username, email, a public key | `vars.nix` |
| The source of a package (release or unstable), or a package workaround | `overlay.nix` ([Overlay workarounds](#overlay-workarounds)) |
| A package that nixpkgs does not have | `pkgs/`. See [Add a package that nixpkgs does not have](#add-a-package-that-nixpkgs-does-not-have). |
| A secret | 1Password, then `modules/secrets.nix`. See [Add a secret](secrets.md#add-a-secret). |

## Apply a change

`~/.nix-config` is a jj repo, colocated with git, on every machine: the switch makes it one
(`home/nix.nix`). Use jj or git in it. Nix sees only the files that git tracks. jj adds a new
file to git's index at its next command, such as `jj st`; with git, run `git add`.

1. Run `nix flake check`. It builds the packages in `pkgs/` and runs ShellCheck on every
   shell script in the repo, found by its `#!` line.
2. Apply:

   | Machine | Command |
   | --- | --- |
   | Mac | `rebuild` |
   | Work laptop (WSL) | `rebuild` |
   | Local Linux VM (`dev-vm`) | `rebuild` |
   | One lab box | Push, then `ssh lab-2 rebuild`, from any machine on the tailnet |
   | All lab boxes | Push, then `for box in lab-1 lab-2 lab-3; do ssh $box rebuild; done` |
   | Steam Deck | Push, then `ssh -t deck bash -lc rebuild`, or `rebuild` on the Deck ([why the login shell](new-deck.md#apply)) |

A lab box and the Deck build themselves from the repo on GitHub, not from your checkout, so
only pushed commits reach them. Orbs connect as `orb`: `ssh orb@lab-2 rebuild`.

On a lab box, `rebuild` runs `nixos-rebuild` in its own systemd unit, `rebuild`, and shows its
output from the journal. A switch that restarts `tailscaled` or `sshd` can drop your SSH
session; the switch keeps going. Read how it ended with `ssh lab-2 journalctl -u rebuild`.

To try a change on a lab box before it is on `main`, push a branch and apply it with `test`:

```sh
ssh lab-2 rebuild test my-branch
```

`test` activates the branch until the next reboot, without making it the default. When it
works, merge the branch and run `ssh lab-2 rebuild`. To undo a `switch`, run
`ssh lab-2 sudo nixos-rebuild switch --rollback`. `nixos-version --configuration-revision` on
a box shows the commit it runs.

To see a value before you apply, run `nix repl`, then `:lf .`, then the option path. For
example: `darwinConfigurations.mac-mini.config.home-manager.users.josh.programs.git.settings`.

### Sentry CLI on the Mac

`modules/darwin/default.nix` declares the trusted `getsentry/tools` tap and
`getsentry/tools/sentry` formula: Sentry CLI v4, whose command is `sentry`. Both pinned nixpkgs
inputs have 2.58.2. Upstream renamed the formula from `sentry-cli`; Homebrew refuses the old
name. Use `sentry` in scripts, not `sentry-cli`: v3's `upload-dsym` is now
`sentry debug-files upload`, and some v3 flags are gone (see Sentry's
[migration guide](https://cli.sentry.dev/migrating-from-v3/)). Rebuild cleanup removes
undeclared Brew packages, so keep the formula declared rather than installing it by hand.

After applying with `rebuild`, check from a new SSH login shell that `command -v sentry`
prints `/opt/homebrew/bin/sentry` and `sentry --version` succeeds. The existing
Homebrew PATH configuration covers login shells; no project-specific PATH change is needed.
This declaration does not configure Sentry authentication or upload symbols. Keep credentials
in the existing owner-only environment file, outside this repo.

### Move a lab box to `rebuild` (once)

A box that colmena deployed has no GitHub or Rex token for Nix yet, so its first `rebuild`
cannot fetch yonder or Rex. Give the first one the Mac's tokens through stdin, so they are
not in a command line or the journal. From the Mac, after the items "Lab GitHub token" and
"Rex packages" are in 1Password and the Mac has applied, for each box:

```sh
ssh lab-2 'sudo install -d -m 700 /root/bootstrap && sudo tee /root/bootstrap/netrc >/dev/null' < ~/.config/nix/netrc
printf 'access-tokens = github.com=%s\nnetrc-file = /root/bootstrap/netrc\n' "$(gh auth token)" | ssh lab-2 'sudo tee /root/bootstrap/nix.conf >/dev/null'
ssh lab-2 'sudo NIX_USER_CONF_FILES=/root/bootstrap/nix.conf nixos-rebuild switch --refresh --flake github:joshuadavidthomas/nix-config#lab-2; sudo rm -r /root/bootstrap'
```

After that, the box has its own tokens, and `ssh lab-2 rebuild` works.

## Add a package that nixpkgs does not have

1. Write the package in `pkgs/<name>.nix`.
2. Add it to `pkgs/default.nix`.
3. Add its name to the `inherit (unstable)` list in `overlay.nix`.
4. Add its name to `packages` in `flake.nix`.
5. Add the package to the configuration, for example to `home.packages`.

## When nixpkgs has an older version

cache.nixos.org has only the packages that nixpkgs defines. If you change the version of a
package, every machine and every orb builds it from source. For a Rust or Go tool, that can
take 20 minutes or more.

1. Wait for nixpkgs, if you can. A version that is on nixpkgs `master` reaches
   `nixpkgs-unstable` in a few days.
2. If you cannot wait, use the release binaries from upstream, as `pkgs/atuin.nix` and
   `pkgs/lisette.nix` do. Use a static build for Linux (`musl` in the name) where there is
   one, so NixOS needs no patching.
3. Build from source only if upstream has no binaries.
4. Write in the package file when to remove it, for example "Drop once nixpkgs reaches
   18.23.0".

## Change the version of a package in pkgs/

1. Change the version.
2. Set the hash to `lib.fakeHash`.
3. Build the package, for example:

   ```sh
   nix build .#atuin
   ```

4. Copy the correct hash from the error into the file.

## Overlay workarounds

Temporary overrides for upstream `nixpkgs` breakages live in `overlay.nix`, scoped as narrowly
as possible so other platforms keep `cache.nixos.org` hits.

### flyctl on Darwin

- **What failed:** `flyctl` 0.5.28 from `nixpkgs-unstable` failed `checkPhase` on macOS
  (`aarch64-darwin`) in `github.com/superfly/flyctl/internal/cli`:
  `TestVersionWithoutHostname` (`internal/cli/hostname_darwin_test.go`) exited with status 71
  (`sandbox-exec: sandbox_apply: Operation not permitted`).
- **Why:** That macOS-only test invokes `sandbox-exec`, which is not permitted inside Nix's
  macOS build sandbox (both on Hydra, preventing a binary cache hit, and on local builds).
- **Workaround:** On Darwin only, `overlay.nix` overrides `unstable.flyctl`'s `checkFlags` to
  append `TestVersionWithoutHostname` to its `-skip=` pattern (Go's `-skip` flag takes a single
  regex, so a second `-skip=` would drop nixpkgs's existing `TestSetupGitHubActionsToken`
  skip). Linux machines keep plain `unstable.flyctl` from the binary cache.
- **When to remove:** Drop the override and move `flyctl` back into `inherit (unstable)` once
  `nixpkgs-unstable` skips `TestVersionWithoutHostname` or disables `doCheck` on Darwin. The
  condition in `overlay.nix` stops applying the override automatically as soon as upstream does
  either, restoring Darwin binary cache hits immediately on the next `flake.lock` update.

## Update everything

Do this about once a week, in this order:

1. [Update inputs](#update-inputs). Record the change. Apply it on each machine.
2. On each machine that you use, run:

   ```sh
   topgrade
   ```

Nix pins the tools in the configuration. topgrade updates what Nix does not pin: Homebrew
and its apps, the npm tools (cf and others), `uv tool` installs, the coding agents, Neovim
plugins, rustup toolchains, and Determinate Nix on the Mac. On Macs it also prunes Homebrew's
download cache (`brew cleanup --prune=all -s`) and trims Nix generations past the latest 5.
`home/topgrade.nix` configures it.

Xcode is installed once via `xcodes` (during bootstrap or `rebuild` if missing) and upgraded
explicitly rather than by `topgrade`:

```sh
xcodes install --latest --select --experimental-unxip --empty-trash
rebuild
```

`rebuild` updates the `/Applications/Xcode.app` symlink to the newly selected Xcode, accepts the
license and downloads the Metal Toolchain.

Apply first, so that topgrade updates what the new configuration installs.

## Update inputs

1. Every Monday, GitHub Actions opens the pull request "Update flake.lock" on the branch
   `update-flake-lock` (`.github/workflows/update-flake-lock.yml`). It updates every input
   except `yonder`, which is private. Rex's login comes from the repo's `flake-update`
   environment ([Rex](rex.md#the-package-login)). Its description lists each input that
   changed. To open it now:

   ```sh
   gh workflow run update-flake-lock.yml
   ```

   No checks run on the pull request. Try it on a lab box before you merge:

   ```sh
   ssh lab-2 rebuild test update-flake-lock
   ```

   Then squash and merge it. GitHub signs the squashed commit.

2. `yonder` moves to a release, not with the other inputs. Once the release is published,
   `scripts/bump-yonder.sh <tag>`, on the Mac or in an orb with a GitHub login, makes the
   commit on a new branch `yonder-<tag>`: it names the tag in `flake.nix`, runs
   `nix flake update yonder`, checks that the package a lab box builds says it is that release,
   runs `nix flake check`, and adds the pin's line to [yonder](yonder.md).

   ```sh
   scripts/bump-yonder.sh v0.1.0-rc12
   git push origin yonder-v0.1.0-rc12
   gh pr create --head yonder-v0.1.0-rc12 --title "yonder: pin v0.1.0-rc12" --body ""
   ```

   Then `rebuild dry-activate yonder-<tag>` on each lab box, squash and merge it, and `rebuild`
   the boxes one at a time, in the order the release's notes give. yonder's deploying-yonder
   skill has the steps.

   To update one input: `nix flake update nixpkgs`. To update all of them: `nix flake update`.

3. Optional: compare the new Mac configuration with the current one:

   ```sh
   nix store diff-closures /run/current-system $(nix build --no-link --print-out-paths .#darwinConfigurations.mac-mini.system)
   ```

4. Apply it on each machine.

If an update breaks a machine:

1. Restore `flake.lock` to its version before the update.

2. Apply.
3. Update one input at a time. Apply after each. Stop at the input that breaks the machine.

## Update firmware

The lab boxes run fwupd, which gets firmware from LVFS. It does not install anything by
itself. Nix pins its version, not the firmware's.

1. List the updates for a box:

   ```sh
   ssh lab-2 fwupdmgr get-updates
   ```

2. Install them. Most updates restart the box to flash, so its VMs stop:

   ```sh
   ssh -t lab-2 sudo fwupdmgr update
   ```

Do one box at a time.

## Roll back

> **Warning:** On the Mac, a rollback removes Homebrew apps that the older generation does not
> declare. This can remove 1Password.

| Machine | Command |
| --- | --- |
| Mac | `rebuild --rollback` |
| Work laptop (WSL) | `sudo nixos-rebuild switch --rollback` |
| Lab box | `ssh lab-2 sudo nixos-rebuild switch --rollback` |

If a lab box does not start, select an older generation in its boot menu.

## Clean up

```sh
sudo nix-collect-garbage --delete-older-than 30d
```

Lab boxes do this every day. Macs run a weekly `launchd` job (`org.nixos.nix-gc`, Sunday 03:30,
logged to `/var/log/nix-gc.log`) that keeps the latest 5 `system` generations and runs
`nix-store --gc`, and also run the same cleanup during `topgrade`. Activation also ensures
`min-free` (10 GiB) and `max-free` (20 GiB) are set in `/etc/nix/nix.custom.conf` so Nix
auto-collects dead paths if a build runs low on space. The same step makes the account a
trusted user there, for Rex's netrc ([Rex](rex.md#the-package-login)).

## If it stops

| What you see | Cause | Action |
| --- | --- | --- |
| `path '…' does not exist` for a new file | Nix sees only the files that version control tracks | Track the file |
| The update-flake-lock workflow fails with `GitHub Actions is not permitted to create or approve pull requests` | The repo does not let workflows open pull requests | In the repo's Settings > Actions > General, turn on **Allow GitHub Actions to create and approve pull requests**. Run the workflow again. |
| A GitHub rate limit error during an update | Nix has no GitHub token | Run `gh auth login`. Apply again. |
| `HTTP error 404` for `github.com/joshuadavidthomas/yonder.dev/archive/…` | yonder is private, and Nix has no GitHub token. On the Mac, `rebuild` passes yours to `sudo`; a bare `sudo darwin-rebuild` does not. | Run `gh auth login`. Apply again with `rebuild`. |
| `gh config set` fails on a read-only file | home-manager writes `~/.config/gh/config.yml` | Set it in `programs.gh.settings` in `home/git.nix` |
| home-manager stops and names a `.bak` file | An old backup is in the way | Move the old `.bak` file. Apply again. |
| `rebuild` on a lab box fails with `Unit rebuild.service was already loaded or has a fragment file` | Another `rebuild` is still running on that box | Wait for it: `ssh lab-2 journalctl -fu rebuild` |
| `infinite recursion encountered` | A module reads `config` to decide what to define | Put the condition in `lib.mkIf` on the value, not around `imports` |

## Agent settings that stay writable

`~/.claude/settings.json` and `~/.codex/hooks.json` are regular files, because Claude installs
plugins and Rex installs its session hooks there. On each switch, Nix merges the settings from
`home/agents.nix` into them. For keys outside `hooks`, Nix wins and other keys remain. In each
hook event, Nix replaces only the entries it wrote on the previous switch, which it records in
`.nix-managed-hooks.json` next to the file, so hooks from Rex and other tools stay. Removing a
non-hook key from Nix does not remove it from the file. Invalid JSON stops the switch rather
than overwriting the file.

A machine with a second Claude Code account lists its config dir in
`agents.claude.extraConfigDirs` (the work MacBook: `.claude_personal`, in
`hosts/work-macbook/default.nix`). Each switch gives that dir the same `CLAUDE.md` and merges
the same settings into its `settings.json`. It also links each skill in `~/.claude/skills` that
the dir lacks, and removes links whose skill is gone. Hooks that Rex or other tools add to
`~/.claude/settings.json` are not copied.

## Option search

- [NixOS](https://search.nixos.org/options)
- [home-manager](https://home-manager-options.extranix.com)
- [nix-darwin](https://nix-darwin.github.io/nix-darwin/manual/index.html)
