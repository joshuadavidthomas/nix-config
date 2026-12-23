# Decisions

The owner made these decisions. Each one has its reason. Progress on them is in the
[roadmap](roadmap.md).

## Machines

- **One user, `josh`, on every machine, except a Mac with another account name.** The lab
  boxes add `orb`, for Amp orbs. A Mac's `mac.json` names its account. On the lab boxes,
  every Mac logs in as `josh`.
  Reason: the work MacBook's account is `joshthomas`, and the employer's single sign-on
  (Platform SSO) is tied to it. A rename to `josh` can stop the company login.
- **Each Mac has its own configuration, like the lab boxes.** `modules/darwin` is what every
  Mac has; `hosts/<name>/default.nix` adds what only that Mac has, such as micro-hunter's
  services on the Mac mini. The bootstrap takes the name.
  Reason: one configuration for all Macs ran one Mac's services on every Mac. Every Mac,
  the work MacBook included, gets the same tools, apps, secrets and homelab access.
- **Homebrew leaves alone the apps that were on a Mac before the bootstrap.** The bootstrap
  finds them before the first switch: it compares `/Applications` and the installer receipts
  with the casks. It records them in `preinstalledCasks` in the Mac's `mac.json`, and
  `modules/darwin` leaves them out on that Mac.
  Reason: on the work MacBook, IT installs and updates these apps. A cask installs over the
  app or adopts it, then updates it, and removes it when the cask goes. The list goes in the
  repo, not in a scan at every switch: a build cannot read `/Applications`, and after the
  first switch, the apps there are Homebrew's own.
- **The bootstrap needs only the new Mac.** It clones the repo, adds a new Mac to it, switches
  from the clone, and at the end commits and pushes what it wrote. A Mac's facts are in
  `hosts/<name>/mac.json`, a file that a script can write, and `flake.nix` finds the Macs
  from these files.
  Reason: a step on another Mac first, to add the new one to the repo, made a second Mac a
  requirement for setting up a Mac.
- **The Steam Deck keeps Valve's SteamOS and Valve's own `deck` user.** It is not a NixOS
  machine. `homeConfigurations.deck` applies the shared `home/` to it with standalone
  home-manager, over the official Nix installer with its Steam Deck mode. Determinate Nix
  does not install there: the write of `determinate-nixd` needs a `/usr/local/bin` that
  SteamOS's read-only root does not allow (nix-installer issue #1285).
  Reason: keeping SteamOS keeps the gaming environment and Valve's hardware support, which is
  the machine's job, and the installer's `/home/nix` store survives SteamOS updates. The lab
  machines' system modules and monitoring stay theirs for now.
- **The Deck applies with `rebuild`, like every other machine, and keeps its sudo password.**
  `rebuild` runs `home-manager switch` from GitHub, then `steamos-etc`, which asks for the
  password only when `/etc` changed.
  Reason: home-manager runs as `deck` and cannot write `/etc`, and steamos-etc does not run
  sudo from activation, so an apply has two halves; one command runs both. A passwordless
  sudo rule for `steamos-etc` would make `deck` root: whatever applies the configuration
  decides what it writes into `/etc`, as with the Mac's `rebuild`.
- **The Deck's login shell stays `bash`; `fish` starts by hand.**
  Reason: a SteamOS update resets `/etc/shells`, and a login shell that is not in it keeps
  both the desktop and SSH from logging in, an outage that looks like a dead machine
  ([SteamOS issue #2922](https://github.com/ValveSoftware/SteamOS/issues/2922)).
- **The Deck gets system integration in stages, and what it gets runs itself.** Stage 2 adds
  the secrets (opnix at the home-manager level, its token in the home at
  `~/.config/opnix/token`), the keep-list and Rex's login server, through the pinned
  steamos-etc-nix — plus one unit of its own: an every-boot lookup of
  `/etc/atomic-update.conf.d`, so an update never blocks on a frozen `/var`. Applies over the
  tailnet and monitoring still wait for the runbook to survive a SteamOS update and a cold
  reboot without a session. Stages: [Set up the Steam Deck](roadmap.md#steam-deck).
  Reason: SteamOS updates drop `/etc` files that no keep-list entry covers and hang
  mid-update on any keep-list entry at all
  ([Valve issue #2957](https://github.com/ValveSoftware/SteamOS/issues/2957)). Nothing may
  depend on home-manager state that the machine's own state files do not survive.
- **The Deck keeps Valve's SteamOS and its own tailscaled.** SteamOS tailscaled comes from the
  Tailscale script's layout (`/opt/tailscale`, on the home partition) and its keep-listed
  files, which this repo does not manage. It serves SSH, once enabled on the Deck. The CLI
  that talks to it in the repo's `rex-tailscale-serve` unit is that daemon's own build, so
  the two cannot drift.
  Reason: replacing an installation that works would only add drift, and it is the only
  connection that an apply comes through today.
- **The Deck keeps opnix's home-manager module.** On the machines NixOS and macOS configure,
  opnix runs as a system service, and the home-manager writes no secrets. The Deck is
  different: it has no system service, so the secrets come in at the home level, and this is
  the one module that uses the HM module (`hosts/deck/default.nix`).
  Reason: the HM module carries its own way of applying the secrets, so atuin's login and
  the signing key land without a system unit that SteamOS would drop on the next update. opnix
  does fail clean on a missing token.
- **Steam's idle suspend on AC power is off, and a repo unit sets it.** Before each Steam
  start, the home-manager user unit `steam-ac-suspend` sets `IdleSuspendACSeconds` to `0`
  ("Never") in Steam's `config.vdf`. The docked Deck stays awake; the screen still goes dark
  on Steam's own timeout, and the power button and the lid still suspend it
  ([Set up the Steam Deck](new-deck.md#staying-on-while-docked)).
  Reason: a value set by hand in Steam's screens is unrecorded, and a reset of Steam's data
  loses it. The unit writes before Steam starts because Steam rewrites the file from memory
  while it runs. A logind inhibitor, `deck-always-on`, came first (2026-11-07 to 2026-11-18)
  and broke Game Mode: Steam starts its suspend screen before it asks logind, does not
  handle the refusal, and stays on that screen until a reboot.
- **Steam web-app shortcuts come from Nix, not NonSteamLaunchers.** `hosts/deck/steam-webapps.nix`
  declares Game Mode streaming/web-app shortcuts (YouTube via the VacuumTube Flatpak, plus
  Twitch, Disney+, and Xbox Cloud Gaming via Flatpak Chrome in kiosk mode). A home-manager user
  unit (`steam-webapps.service`) merges only the shortcuts Nix owns into `shortcuts.vdf` before
  each Steam start, fetches missing SteamGridDB artwork into `config/grid/` without overwriting
  custom images, sets native Gamescope resolution in `localconfig.vdf`, and installs
  deterministic Steam Input controller templates (`browser` mouse/scroll for Twitch and Disney+)
  across all controller types in Steam's `configset_*.vdf` files without clobbering manual
  layout edits.
  Reason: NonSteamLaunchers' desktop script and background scanner left untracked files and
  vendored Python modules in `~/.config/systemd/user/` just to write a few Chrome shortcuts.
  Tracking them in Nix matches `steam-ac-suspend`'s pre-start pattern, leaves all other
  non-Steam shortcuts (EmuDeck, Heroic, Battle.net) untouched, and survives a Deck wipe.
- **Rex runs on the Deck like the lab boxes.** The login server as a system unit through
  steamos-etc, identified against the deck's own tailscaled, reachable through Tailscale
  Serve on 7297, and a single policy file `/etc/rex/accounts.jsonc` mapping the owner's
  Tailscale login to the account `deck`. It is one root process, one Serve mapping, no
  second tailnet identity. It runs `--pam=false`: a prebuilt rex binary cannot dlopen
  SteamOS's PAM modules (their libraries sit off its loader path), so rex's shadow checks
  do the admission, its container mode. The lab boxes keep the Rex module's own PAM stack.
  The account differs from the lab boxes: `deck`, not `josh`, the
  one account exception above.
- **Amp orbs log in to the lab boxes as `orb`, not `root` or `josh`.** `orb` has passwordless
  sudo, like `josh`.
  Reason: the risk is an agent's mistake, not an attacker. A separate user keeps agents out of
  `josh`'s keys and home, and makes root a deliberate step that the journal records. Isolating
  the lab from the rest of the LAN is the network's job (VLANs), not the boxes'.
- **Every machine gets the same home.** `home/` gives the Mac, WSL, the lab boxes and VMs the
  same shells, tools, languages and coding agents. Only what a platform cannot have is
  different: Mac apps, WSL interop, server services. These go in `hosts/<name>/`.
  Reason: the same environment on every machine is the purpose of this repo.
- **The work MacBook has a second Claude Code account, kept in step with the first.** Its
  config dir is `~/.claude_personal` (`CLAUDE_CONFIG_DIR`). `hosts/work-macbook` lists it in
  `agents.claude.extraConfigDirs`, so it gets the same `CLAUDE.md`, the same Nix settings and
  links to the skills in `~/.claude/skills`
  ([Agent settings that stay writable](changes.md#agent-settings-that-stay-writable)).
  Reason: the work MacBook is the one machine with separate work and personal Claude accounts;
  both should behave the same.
- **The Mac keeps its sudo password.** Agents edit and build the Mac configuration; the owner
  runs `rebuild`. WSL and the lab boxes have passwordless sudo.
  Reason: the Mac mini has no Touch ID, and passwordless sudo would let any agent on the Mac be
  root. A sudo rule for `rebuild` alone does not help: an agent that applies the
  configuration can put root access in it.
- **The Mac mini runs headless with voxl over Tailscale Serve, FileVault off, and auto-login
  on.** `pkgs/voxl.nix` builds voxl from source against its patched `x264`, and
  `hosts/mac-mini/voxl.nix` pairs it with a Nix-built `CGVirtualDisplay` LaunchAgent
  (`hosts/mac-mini/voxl-display.m`) exposing 60 Hz HiDPI modes across 16:10, MacBook Pro, 16:9,
  and split-screen aspect ratios. `voxl` is wrapped in `/Applications/Voxl.app` and runs
  directly as a nix-darwin user LaunchAgent with `--enable-basic-auth=false`,
  `--enable-resize=true`, `--capture-scale=2`, `--max-capture-pixels=11000000`,
  `--encoder-threads=4`, and `--microphone-enabled=true` (via `blackhole-2ch`), exposed on
  Tailscale Serve HTTPS port 6901 with display and computer sleep disabled
  ([voxl on the Mac mini](voxl.md)).
  Reason: FileVault disables auto-login and blocks headless boots at the pre-boot unlock prompt
  before Tailscale or voxl can start. Hardware HDMI dummy plugs expose fixed 16:9 EDID modes
  (and no 60 Hz 16:10 HiDPI ladder), so a `CGVirtualDisplay` lets `--enable-resize=true` match
  any browser window cleanly at 60 Hz Retina without letterboxing or a separate GUI app.
  Tailscale Serve gives WebCodecs the HTTPS it requires and gates access to the tailnet without
  a second password. Copying the binary into a stable `.app` only when its Nix store path
  changes keeps macOS Screen Recording and Accessibility grants intact across unrelated
  rebuilds.
- **The lab boxes are general servers.** They run Nix builds, GitHub runners, remote agents in
  their own worktrees, VMs and self-hosted services. They are not minimal servers.
- **`dev-vm` is a local `aarch64-linux` NixOS desktop VM in UTM, running Niri.** It uses UTM's
  QEMU backend with Apple Hypervisor (`hvf`) and VirGL 3D (`virtio-gpu-gl-pci`) — Apple
  Virtualization only exposes a 2D `virtio-gpu`, and Niri rejects software EGL renderers —
  enables `boot.binfmt.emulatedSystems = [ "x86_64-linux" ]`, auto-logs `josh` into Niri via
  `greetd`, and uses the personal git email (`josh@joshthomas.dev`). It runs the 1Password
  desktop app + SSH agent for commit signing, opnix for Atuin, MonoLisa fonts and Nix flake
  tokens, and Foot + Rex (CLI + local user server, since Rex has no native Linux GUI client
  yet) alongside Zed and Chromium ([Set up dev-vm](new-dev-vm.md)).
  Reason: gives a full hardware-accelerated Wayland scrollable-tiling Linux desktop in a
  fullscreen macOS Space using an open-source hypervisor, while sharing `home/` with every
  other machine.
- **The work MacBook serves its local models from one oMLX server, at
  `https://omlx.localhost`** ([Local models](omlx.md)). oMLX comes from its Homebrew formula with
  the custom kernels and runs as a nix-darwin user agent with settings from Nix; it hands Qwen4
  to Splash. LM Studio only downloads the models. Only the work MacBook has it.
  Reason: one endpoint and one memory manager for every local model. LM Studio's oMLX runtime
  drops oMLX's DFlash settings, which halves Glimmer's speed; oMLX on its own serves Glimmer
  with DFlash and Qwen4 through Splash at LM Studio's speed. The formula, not oMLX's menu bar
  app, because the app keeps its settings itself, outside the repo. The models are on this Mac.
- **Caddy runs from nixpkgs as a user agent on the work MacBook, with its sites in Nix
  (`caddy.sites`).** It replaced a Caddy that Homebrew's own service ran.
  Reason: Nix owns the CLI tools, and Homebrew's cleanup would have removed an undeclared Caddy.
- **The work MacBook runs one `swamp serve host` for the swamp repos it serves**
  ([swamp](swamp.md)), a nix-darwin user agent on tailnet port 8443, each repo a workspace at
  `/w/<name>`, for now; it moves to the Mac mini later. Tailscale Serve is its proxy, and
  swamp-club OAuth the sign-in. swamp itself stays its own self-updating build in `~/.local/bin`.
  Each workspace is its own clone in `~/.swamp/workspaces/`, never a checkout anyone works in.
  Reason: a serve that owns the gabenbot datastore, so other machines (the Grok bot) write
  through it instead of holding R2 keys, and one address for every repo with no port or Nix
  change per repo. It ran as a plain `swamp serve` per repo while apps loaded blank behind the
  host's `/w/<name>` paths (swamp-club#6149, fixed). 443 is Caddy's. A serve sharing a checkout
  with a signed-in member had its sign-ins overwritten.
- **Later, microvms can take agent and development work off the lab boxes.** Then a lab box can
  get less of `home/`, and the VMs get all of it.
- **Shared modules decide how; each host decides what.** A module in `modules/` gives every
  machine that imports it the same way of doing something, with defaults. A host changes a
  default in `hosts/<name>/` only for a fact about that machine, such as its disk or its root
  filesystem.
  Reason: the machines stay alike, and what differs is in one place per machine.
- **The lab boxes swap to zram, compressed in memory, not to disk.**
  Reason: without swap, a box that runs out of memory kills a process, such as a VM or
  yonderd. zram needs no partition, so the installed boxes get it without a reinstall.
- **A lab box's root is ext4, unless its host chooses another filesystem.** A box moves to
  another filesystem, for example XFS for yonder's reflink clones, only when it is installed
  again, one box at a time.
  Reason: the format applies only at install. One setting for all boxes would stop every box
  that was not installed again from starting. yonder works on any filesystem; XFS only makes
  its creates faster.

## Network

- **The lab is a trusted network behind Tailscale.** The lab boxes are not open to the
  internet. Where simple and hardened conflict, choose simple.
- **A new lab box joins Tailscale by itself, with the tag `lab`.** It uses the secret of a
  Tailscale OAuth client, from 1Password.
  Reason: no lab box is set up by hand. An auth key expires after 90 days at most; the client
  secret does not. A tagged node's key does not expire.
- **The Steam Deck is a tagged node, with the tag `deck`.** It carries no personal identity,
  and its key does not expire.
  Reason: it is a machine, not a personal device, on the same tailnet, and it should outlive
  a login the same way the lab boxes do. Tagging after today's login was a console action
  (the deck was already enrolled); a tag applied that way does not clear a key's expiry, so
  the expiry was switched off by hand in the same place
  ([Set up the Steam Deck](new-deck.md#on-the-tailnet)).
- **Ports with one host on the Aruba S2500 (10.0.0.10) use portfast; ports to APs, switches
  and the router do not.** The MSTP profile `edge-host` has `portfast` and no `bpduguard`, on
  GE0/0/0 (Deck dock), 0/0/1 (MacBook), 0/0/12, 0/0/14 and 0/0/16 (lab-1, lab-2, lab-3). It
  is switch configuration, not in this repo.
  Reason: without portfast a port waits about 30 seconds before it forwards, so a booting lab
  box fell back to a 169.254 address, started Tailscale without a network and took 3 minutes
  to boot; with it, 35 seconds. No `bpduguard`, so a switch plugged into one of these ports
  joins spanning tree instead of shutting the port.

## Monitoring

Design: [Homelab monitoring](research/homelab-monitoring.md).

- **The monitoring machine on Fly joins the tailnet.** The lab boxes send to it over
  Tailscale, and Grafana is reached over Tailscale.
  Reason: the lab is a trusted network behind Tailscale. VictoriaMetrics and VictoriaLogs have
  no per-client auth, and a public endpoint would need a token on each lab box.
- **Grafana signs you in with your Tailscale identity.** `tailscale serve` passes the user's
  login, and Grafana trusts it from 127.0.0.1 only. New users are Viewers; the owner is Admin.
  `admin` with its password stays, for the API, as the break-glass.
  Reason: no Grafana password to keep for everyday use, and the tailnet already says who you
  are. A role is never taken from a header: serve strips only its own headers, so a role
  header would be the client's to set.
- **The monitor has its own tag, `tag:monitor`, and no public IP.** The tailnet policy lets
  lab boxes reach it on ports 8428 and 9428 only.
  Reason: lab boxes may not open connections on the tailnet. `tag:lab` would also give the
  monitor what lab boxes get: SSH from orbs and approved subnet routes.
- **The monitor is a multi-container Fly machine, deployed with `fly machine run
  --machine-config`.** Each service runs from its publisher's image. The files are in
  `monitor/` in this repo.
  Reason: the services are the usual Docker Compose stack, so there is no image to build and
  no process supervisor to keep. The Vector configuration, the alert rules and the dashboards
  depend on each other, so they change in one pull request.
- **Metrics are kept 1 year and logs 30 days, on the machine's volume. Backups go to R2
  each night.**
  Reason: neither VictoriaMetrics nor VictoriaLogs reads data from object storage, and at
  homelab volume a 10 GB volume holds years. History in R2 that is queried when needed is the
  Basin lake's job.
- **The heartbeat is a Cloudflare Worker with a Durable Object.** The monitor pings it through
  the hark relay; when the pings stop for 5 minutes, it tells hark.
  Reason: it must run outside the monitor, and Cloudflare will be used anyway (the Basin lake).
  A Durable Object's alarm needs no polling, and Cloudflare retries it when hark fails.
- **What needs you even at night is a hark on-call page; the rest are silent notifications.**
  Pages: a box silent, a drive failing or warning, the monitor silent.
  Reason: hark's ordinary notifications have no sound. Its on-call pages have a sound and
  repeat until acknowledged. They are not time-sensitive on the phone: hark's iOS app lacks
  Apple's time-sensitive entitlement, so iOS treats them as ordinary. To get them through a
  Focus, allow Hark in that Focus.
- **No logs from inside yonder's VMs.** The monitor collects what the host sees of a VM (its
  unit, CPU, network), not what runs in it.
  Reason: the VMs are guests, sandboxes for agents and other workloads. What happens inside them
  is theirs, and the monitor would become a place their data ends up, kept for 30 days.
- **The heartbeat Worker's logs stay in Cloudflare (Workers Logs).**
  Reason: VictoriaLogs listens only on the tailnet, and Cloudflare isn't on it. When the Basin
  lake comes, the Worker's logs can go there with the rest.
- **Alerts go to hark, and only alerts that need you soon. No Discord.**
  Reason: an alert that is not read, or that is so frequent it gets ignored, does nothing, and
  a Discord channel would not be read. The record of past alerts is in Grafana. Discord was
  set up first only because Alertmanager supports it natively; that was not a choice. A relay
  on the monitor rewrites Alertmanager's messages into hark's JSON.
- **No UPS.** The old one died, so nothing runs NUT.

## Secrets

- **1Password is the only source of secrets, on every machine.** sops goes away.
  Reason: the secrets are already in 1Password. sops only added a second system.
- **opnix reads the secrets, with a 1Password service account, on every machine.** The Mac uses
  the same service account as the other machines, not the 1Password app integration. The
  service account token is the only secret that a machine gets from outside opnix: `rebuild`
  copies it from 1Password on the Mac and WSL, and nixos-anywhere copies the Mac's token to a
  lab box at install. Your user on the Mac can read the token, so agents on the Mac can read
  the vault.
- **Start with one shared vault, `dotfiles`, that the service account reads.** Split it later
  by reader, for example a separate vault for agents in sandboxed VMs.
  Reason: a service account cannot get access to more vaults after it is created. New items in
  a vault that it can already read need no change.
- **The account is 1Password Families.** Service accounts have a limit of 1,000 requests a day
  for the whole account. Check the use with `op service-account ratelimit`. If the limit is a
  problem, add 1Password Connect support to opnix in a fork. An overlay cannot change opnix,
  because its modules build their own package. A Connect server must run outside the lab and
  be reachable over Tailscale.
- **No SSH agent forwarding to the lab boxes.**
  Reason: agents on the boxes must work when the Mac is not connected.

## Git signing

- **All commits are signed.** WSL and `dev-vm` sign with the 1Password key, through
  1Password's signer.
- **The lab boxes share one signing key.** The key is kept in 1Password and registered on
  GitHub as a signing key. Agents commit as the owner; they do not have a separate identity.
  Reason: the owner's own key stays in 1Password, and there is one key to manage.
- **The Macs have their own signing key, which opnix writes to a file.** It is the item
  "Mac signing key" in `dotfiles`, not the lab key, and is registered on GitHub as a signing
  key.
  Reason: 1Password's signer asked for approval, which stopped work when the owner was away.
  The lab key is for the lab.
- **jj signs with the Macs' key too, on the Macs only.** Reason: on WSL and `dev-vm`,
  each jj snapshot would ask 1Password.
- **The Macs reach GitHub over HTTPS, with gh's token.** Git rewrites GitHub's SSH URLs.
  Reason: a push over SSH also waits for 1Password. SSH to other hosts still uses its agent.

## Updates

- **Homebrew installs and updates itself.** Its own installer installs `brew` (bootstrap.sh),
  and `brew update` keeps it current. Nix only declares the formulae and casks.
  Reason: Homebrew releases about twice a week. Pinned in the flake, it had to be bumped by hand.
- **Tools that release faster than nixpkgs update themselves.** The coding agents and cf are
  installed with their own installers or npm, not packaged in Nix.
- **Xcode is installed with `xcodes`, not the Mac App Store (`mas`).** `bootstrap.sh` and
  `rebuild` run `xcodes install --latest` (with bundled `aria2`) as your user when no Xcode
  bundle is in `/Applications` yet, and activation keeps `/Applications/Xcode.app` symlinked
  to the active bundle, sets `xcode-select`, accepts the license and fetches the Metal
  Toolchain. Later upgrades stay manual (`xcodes install --latest --select --experimental-unxip
  --empty-trash`, then `rebuild`).
  Reason: `mas` downloads are slow and fragile on Xcode's ~15 GB archive and would stall
  routine `rebuild` or `topgrade` runs when Apple ships an update; `xcodes` downloads in
  parallel from Apple Developer, supports multiple versions, and runs interactively as your
  user for Apple ID + 2FA instead of inside root activation.
- **A weekly GitHub Actions workflow opens a pull request that updates `flake.lock`.** It
  updates every input except `yonder`, which moves only to a release. Rex's package token is a
  secret of the `flake-update` environment, which only `main` can use. Merging the pull
  request is still a manual step.
  Reason: the lock went a month without an update (nixpkgs pinned at October 7), so the lab
  boxes stayed on kernel 6.18.55 after its fix shipped.
- **`yonder` is pinned to a release by a script, not a workflow** (`scripts/bump-yonder.sh`),
  run with the person's or the orb's own GitHub login, then a pull request. GitHub signs the
  squash-merge, so the lab key does not sign a pin. The dry-activate on each box, the merge and
  the rebuilds stay manual.
  Reason: the pin moved eleven times in seven days, each time seven steps by hand. A workflow
  would need a token in this repo that reads the private yonder repo, one more credential
  between the two, for a step that is one command.
- **topgrade updates what Nix does not pin. Run it by hand about once a week, after the Nix
  update.** Steps are in [Update everything](changes.md#update-everything).
  Reason: the Mac keeps its sudo password, so a scheduled run cannot finish. A run by hand
  also shows what changed, when a beta tool breaks.
- **topgrade does not run its `system` step on NixOS.**
  Reason: that step runs `nixos-rebuild` without `--flake`, which builds `/etc/nixos`, not
  this repo.

## Deploys

- **Each lab box builds and applies itself from the repo on GitHub, with `rebuild`.** Any
  machine on the tailnet deploys over SSH: the Mac, WSL, or an orb as `orb`. There is no
  colmena, and root has no SSH key of its own.
  Reason: what runs on a box is always a commit. An orb's checkout goes away with the orb, so
  a deploy from it of changes that were not committed could leave a box with a configuration
  that exists nowhere. Each box evaluates itself, so no deploying machine needs the memory or
  the inputs. To try a change, push a branch and apply it with `rebuild test`.
- **The lab boxes keep a GitHub token and Rex's package token, through opnix.**
  Reason: a box fetches the flake's inputs itself. yonder is a private repo.
- **A lab box gets the opnix token once, at install.** It is copied again only when it is
  replaced (docs/secrets.md).
  Reason: colmena copied it at each deploy; without colmena, a deploy has no token to copy.

## Rex

Details: [Rex on the lab boxes](rex.md).

- **Every lab box runs Rex's login server, from the Rex flake's NixOS module.**
  Reason: each caller gets a Rex server as their own account, and sessions survive restarts
  and upgrades. The shared server runs everything as one `rex` account, and an upgrade ends
  every session.
- **The login server listens through Tailscale Serve, in HTTPS on Rex's port, 7297. Not on
  443, not on a plain tailnet address, and not through Rex's built-in Tailscale.**
  Reason: Rex for iOS needs HTTPS, which Serve gives with the tailnet's certificates, and the
  box's own tailscaled identifies callers. 443 stays free for anything else that serves HTTPS
  on a box. Serve and a plain listener can't share a port, and one listener is simpler.
  Built-in Tailscale would add each box to the tailnet a second time.
- **Every machine gets the same Rex keybinds (`home/files/rex`).**
  Reason: each Rex server reads its own `init.lua`, so a session on a lab box uses the box's.
- **The `snapshot` channel, pinned by `flake.lock`.** Rex updates with `nix flake update rex`,
  not by itself.
  Reason: it is the only supported way on NixOS.
- **Until Rex's first release, its package login is in 1Password and in an Amp project
  secret.** The Mac reads it with opnix; orbs get it from Amp.
  The lab boxes read it with opnix too.
  Reason: the flake input needs it wherever the lab boxes are evaluated: on the boxes
  (`rebuild`), the Mac (nixos-anywhere, `nix flake check`) and orbs (`nix flake check`).
  Without it in orbs, every orb's setup would fail.

## Project environments

- **direnv, with nix-direnv, loads project environments.** The mise `layouts` plugin from the old
  dotfiles is not used.

## Not decided

- The repo structure: layers, as now, or one file per feature, as in
  [Goxore/nixconf](https://github.com/Goxore/nixconf). Decide when the lab boxes get roles.
- The VM tool: microvm.nix, libvirt or incus.
- How remote agents are started and controlled.
