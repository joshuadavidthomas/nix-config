# nix-config

Nix configuration for my Macs, my work laptop and my homelab.

## What this does

Every machine I use gets its tools and settings from this repo. A new Mac is one command, a
new homelab box is one install, and a bad change is one rollback. I built it to stop setting
up each machine by hand.

## Tech stack

| Part | Technology |
| --- | --- |
| Package manager | [Nix](https://nixos.org), with flakes. Determinate Nix on the Mac. |
| Mac | [nix-darwin](https://github.com/nix-darwin/nix-darwin), with Homebrew for Mac apps |
| Work laptop | [NixOS-WSL](https://github.com/nix-community/NixOS-WSL) |
| Local Linux VM | NixOS (`aarch64-linux`) in [UTM](https://mac.getutm.app/) with [Niri](https://github.com/YaLTeR/niri) |
| Homelab | NixOS, installed with [nixos-anywhere](https://github.com/nix-community/nixos-anywhere) and updated by each box from GitHub, over SSH on Tailscale |
| Steam Deck | [SteamOS](https://steamos.com) left as Valve ships it; the shared [home-manager](https://github.com/nix-community/home-manager) configuration applied as a standalone flake |
| User settings | [home-manager](https://github.com/nix-community/home-manager), shared by all machines |
| Secrets | 1Password, read with [opnix](https://github.com/brizzbuzz/opnix) and a service account |
| Monitoring | VictoriaMetrics, VictoriaLogs and Grafana on a [Fly](https://fly.io) machine, fed by Vector on the lab boxes |

## Getting started

Set up a Mac. A name that is not in `hosts/` yet adds the Mac to the repo:

```sh
curl -fsSL https://raw.githubusercontent.com/joshuadavidthomas/nix-config/main/bootstrap.sh | sh -s -- <name>
```

Then apply changes with:

| Machine | Command |
| --- | --- |
| Mac | `rebuild` |
| Work laptop | `rebuild` |
| Local Linux VM (`dev-vm`) | `rebuild` |
| Homelab | Push, then `ssh lab-1 rebuild`, from any machine on the tailnet |
| Steam Deck | Push, then `ssh -t deck bash -lc rebuild` |

Docs:

- [Set up a new Mac](docs/new-mac.md)
- [Set up NixOS-WSL](docs/new-wsl.md)
- [Set up dev-vm (UTM + Niri)](docs/new-dev-vm.md)
- [Set up a lab box](docs/new-lab-box.md)
- [Set up the Steam Deck](docs/new-deck.md)
- [Sunshine on the Deck](docs/sunshine.md)
- [voxl on the Mac mini](docs/voxl.md)
- [Local models on the work MacBook](docs/omlx.md)
- [swamp on the work MacBook](docs/swamp.md)
- [yonder on the lab boxes](docs/yonder.md)
- [Rex on the lab boxes](docs/rex.md)
- [Make a change](docs/changes.md)
- [Secrets](docs/secrets.md)
- [Decisions](docs/decisions.md)
- [Roadmap](docs/roadmap.md)
- [Amp orbs](docs/orbs.md)
- [The monitor](docs/monitor.md)

Research:

- [Homelab monitoring](docs/research/homelab-monitoring.md)

## How it works

`flake.nix` has one configuration for each machine: one for each Mac in `hosts/` that has a
`mac.json`, such as `mac-mini`, then `work-wsl`, `dev-vm`, and `lab-1`, `lab-2` and so on. `lib/mksystem.nix` builds each of them the same
way: the overlay, the base module for the OS in `modules/`, and home-manager with `home/` for
the user. So every machine has the same shells, tools, languages and coding agents. The Steam
Deck is not one of these: it runs Valve's SteamOS, so `homeConfigurations.deck` applies the
same `home/` to its `deck` user as a standalone home-manager (`lib/mkhome.nix`,
[Set up the Steam Deck](docs/new-deck.md)). `hosts/<name>/` adds what only that machine or
machine can have, such as the Mac mini's micro-hunter services, headless [voxl](docs/voxl.md)
remote desktop (with display sleep disabled and `blackhole-2ch`), and external NVMe `OLLAMA_MODELS`
path, the work MacBook's [local models](docs/omlx.md) at `omlx.localhost` behind Caddy and its [swamp host](docs/swamp.md) on the tailnet, WSL interop, or the Deck's
`steamos-etc` services and declarative Steam web-app shortcuts. The Macs share
`modules/darwin`, which has the Mac apps from Homebrew, Mole's `mo` CLI, the Hex app, `xcodes`
(installing Xcode on the first bootstrap or `rebuild` if missing and keeping
`/Applications/Xcode.app` symlinked to the active bundle), and weekly
Nix garbage collection (`launchd.daemons.nix-gc` plus `min-free`/`max-free` in
`/etc/nix/nix.custom.conf`, which also makes the account a trusted user). A Mac's `mac.json` has its account name, which can be other than `josh`, and the
apps that were on it before Homebrew, which Homebrew leaves alone there.
The lab boxes share `modules/nixos/server.nix`, which also sets up their monitoring:
the exporters, and Vector, which reads them and tailscaled's metrics ([Homelab monitoring](docs/research/homelab-monitoring.md)). They send to
the monitor, a Fly machine whose containers are declared in `monitor/` ([The monitor](docs/monitor.md)). Values that more than one machine
uses, such as the username and the public keys, are in `vars.nix`. `server.nix` also runs
Rex's login server, so Rex for Mac can open sessions on the boxes over Tailscale
([Rex on the lab boxes](docs/rex.md)).

The lab configurations enable yonder's experimental sparse memory pauses
([yonder on the lab boxes](docs/yonder.md)).

`overlay.nix` selects the source of each package. Command-line tools come from
`nixpkgs-unstable`. Runtimes and libraries come from the release. Packages that nixpkgs does not
have are in `pkgs/`, and temporary upstream build workarounds (such as skipping a
sandbox-incompatible Darwin test in `flyctl`) are documented in
[Overlay workarounds](docs/changes.md#overlay-workarounds).

The Mac declares some current CLI tools in Homebrew, including Sentry's `sentry` CLI for app dSYM
uploads. Declaring its tap and formula keeps rebuild cleanup from removing it. Homebrew's
`bin` directory is on the login-shell PATH, including SSH builds.

Coding agents (Amp, Claude Code, Codex, opencode, pi) install and update themselves. Nix only makes
sure that they are installed, and writes their settings. Claude Code's settings and Codex's hooks
stay writable so Claude and Rex can add to them; Nix merges its own on each switch. Cloudflare's `cf`
CLI is installed the same way, with npm, because it is in beta and releases too often to pin. topgrade updates what
Nix does not pin. See [Update everything](docs/changes.md#update-everything).

Secrets are in 1Password, not in the repo. On every machine, opnix reads them with a
1Password service account and writes each one to a file. An apply copies the service account
token from 1Password to the machine. `modules/secrets.nix` declares the secrets. A new lab
box gets the token at install, and joins Tailscale by itself with a Tailscale OAuth client
from 1Password.

## License

[MIT](LICENSE).
