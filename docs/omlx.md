# Local models on the work MacBook

The work MacBook serves its local models from one [oMLX](https://github.com/jundot/omlx)
server (`hosts/work-macbook/omlx.nix`), at:

```text
https://omlx.localhost/v1
```

It speaks the OpenAI and Anthropic APIs, so opencode and pi use it as a provider. oMLX loads a
model on its first request, unloads it after 15 minutes idle, and evicts the least recently used
model when the next one needs the memory, so asking for another model is all a switch takes.
The first request after a switch waits about 5 to 10 seconds for the load.

| Model id | Engine | Speed (M5 Pro, 600-token answers) |
|---|---|---|
| `qwen4-35b-a3b` | [Splash](https://github.com/incoai/splash), with the RadixArk DFlash2 draft | about 130 tok/s |
| `muse-glimmer-1.5-30b` | oMLX, with a DFlash-2 draft; reasoning effort `low` by default | about 30 to 37 tok/s |
| `qwen3.8-27b` | oMLX | about 17 tok/s |

## How it is wired

- **The weights:** LM Studio's downloads in `~/.lmstudio/models`. LM Studio only downloads
  them; it does not serve them. The start script links each one into `~/.omlx/models` under its
  model id.
- **oMLX (`org.nixos.omlx`):** the `jundot/omlx` Homebrew formula with its custom kernels,
  started by a nix-darwin user agent on `127.0.0.1:8765`, with oMLX's base path `~/.omlx`. On
  each start the script writes `model_settings.json` from Nix and merges Nix's values into
  `settings.json`, so the Nix values win and oMLX keeps the rest. Logs go to
  `~/Library/Logs/omlx.log`.
- **Memory:** `--memory-guard-gb 34`, under macOS's 37.4 GB GPU limit on this 48 GB Mac.
  oMLX's default guard, about 20 GB, put part of Qwen4 on the SSD and made it about 2.5x
  slower. The prefix caches on the SSD keep at most 30 GB each (oMLX's and Splash's).
- **Splash:** the `incoai/tap/splash` formula. oMLX starts it for Qwen4 (`external_engine`)
  and stops it when Qwen4 unloads. The options are LM Studio's (`bf16` KV cache, `auto`
  activations); oMLX's own defaults were about 15% slower. Splash serves only some families
  (`splash families`), not Glimmer.
- **Caddy (`hosts/work-macbook/caddy.nix`, `org.nixos.caddy`):** from nixpkgs, as a user agent,
  with its data in `~/Library/Application Support/Caddy`. `caddy.sites` holds its sites:
  `swamp.localhost` and `omlx.localhost`. Logs go to `~/Library/Logs/caddy.log`.
- **HTTPS:** Caddy signs the `*.localhost` certificates with its local authority. Activation
  trusts its root in the System keychain when it isn't yet, which covers browsers and curl; on
  a new Mac, Caddy makes the root on its first start, so the second `rebuild` trusts it. Node and Bun, which opencode
  and pi run on, don't read the keychain, so `NODE_EXTRA_CA_CERTS` points them at the root, in
  terminals (home-manager) and in apps started from the Dock (`launchctl setenv`). An app
  already running when it changed needs a restart.

## Add a model

1. Download it in LM Studio, in MLX format.
2. Add it to `models` in `hosts/work-macbook/omlx.nix`: its id, its folder in
   `~/.lmstudio/models` and any settings, such as a DFlash draft.
3. `rebuild`, then add the id to opencode's and pi's `omlx` provider.

## Check it

```sh
curl -s https://omlx.localhost/v1/models
tail -f ~/Library/Logs/omlx.log  # "Serving … through Splash", "DFlash drafter loaded", evictions
launchctl kickstart -k gui/$(id -u)/org.nixos.omlx  # restart it
```
