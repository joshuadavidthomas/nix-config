# swamp on the work MacBook

The work MacBook runs one `swamp serve host` (`hosts/work-macbook/swamp.nix`) at
`https://work-macbook.tail014d2.ts.net:8443`. It runs a serve for each workspace it hosts, at
`<address>/w/<name>`:

| Workspace | Address | Clone | What it is |
|---|---|---|---|
| gabenbot-swamp | `https://work-macbook.tail014d2.ts.net:8443/w/gabenbot-swamp` | `~/.swamp/workspaces/gabenbot-swamp` | The Steam deal radar. Team mode: this serve owns its R2 datastore (claimed for this address) and runs its schedules |

The address itself is the root, `host-root` (`~/.swamp/workspaces/host-root`), which takes the
`swamp serve workspace` commands. A workspace's dashboard is at `<address>/dashboard/w/<name>`
and an app at `<address>/apps/w/<name>/<app>`, such as
`/apps/w/gabenbot-swamp/@josh/radar-boards`. Sign in there with swamp-club.

`serve host` is a preview: `host.yaml`, the state folder and the commands may change in any
release. It used to load apps blank ([swamp-club#6149](https://swamp-club.com/lab/6149), fixed in
swamp 20261221 and later); a plain `swamp serve` per repo, each at the root of its own port, is
the way back if the host breaks again.

meeting-notes still runs its own `swamp serve` (`club.swamp.serve`, from `swamp serve daemon
enable`), at `https://swamp.localhost` through Caddy. It moves here once it has real auth.

## How it is wired

- **One user agent (`org.nixos.swamp-serve-host`):** swamp's own self-updating build in
  `~/.local/bin`, running `swamp serve host`. Logs go to `~/Library/Logs/swamp/host.log`; each
  workspace's state and the reason it is stopped are in `~/.swamp/host/<name>.status.yaml`.
- **`~/.config/swamp/host.yaml`** (by hand, not Nix): the listener on loopback port 9100, the
  address, and `trust-proxy: true` for Tailscale Serve. Restart the host after changing it.
- **The root, `host-root`:** its `.swamp/serve.yaml` has `dashboard: true` (a workspace's
  dashboard pages come from the root) and OAuth for Josh alone, since whoever can sign in to the
  root can create workspaces and run code as Josh.
- **Each workspace is its own clone** in `~/.swamp/workspaces/`, never a checkout anyone works
  in, such as `~/Code/gabenbot-swamp`. A checkout that signs in to the serve keeps its own copy
  of the datastore in `.swamp/`, and a serve sharing that folder has its sign-ins overwritten.
  The clone holds `.swamp/serve.yaml` (auth, dashboard, schedules), `.swamp/serve.env` (its own
  environment, such as `AWS_PROFILE`; mode 600) and the vault's keys under `.swamp/secrets/`,
  none in git. Run no swamp commands in a clone while its serve runs: they rebuild its `.swamp/`
  under the serve ([swamp-club#6155](https://swamp-club.com/lab/6155)).
- **Deploying:** after changing code under a repo's `extensions/`, `git pull` in the
  workspace's clone and send the host SIGHUP, which reloads every ready serve ("Check it").
  Behavior and workflow definitions reach the serve through the datastore (`managedConfig: true`).
- **Members:** other checkouts, agents' included, put the workspace's address in `serverAddress`
  and sign in as Josh with `swamp auth server-login --server <workspace address>`.
- **Tailscale Serve:** tailnet-only HTTPS on 8443 to the loopback port. Activation sets it on
  each switch. Not 443: Caddy listens on `*:443`, the tailnet address included, and answers
  there first.
- **swamp-club key:** `~/.config/swamp/serve-host-api-key` (mode 600, not in Nix) holds a
  collective token with scopes `serve:*,oauth:manage`, which every serve reads through
  `SWAMP_API_KEY_FILE`. Serve uses it to set up OAuth and look up usernames unattended; without
  it a workspace's first start waits for a device approval. Make it with
  `swamp auth token create --collective josh --scopes 'serve:*,oauth:manage' --json | jq -r .token`.

## Add a workspace

1. Clone the repo to `~/.swamp/workspaces/<name>`. Give the clone a `.swamp/serve.yaml` with
   `version: 2`, `dashboard: true` and auth other than `none` (no listener keys: those are the
   host's), a `.swamp/serve.env` for its environment, and the vault keys its workflows need.
2. `swamp workspace import ~/.swamp/workspaces/<name>`, then
   `swamp serve workspace resume <name> --server https://work-macbook.tail014d2.ts.net:8443`.
3. For a shared v3 datastore: `swamp datastore config migrate` in the clone before step 2, then,
   once it runs, `swamp datastore claim --address <workspace address> --server <workspace
   address>`; commit `managedConfig: true` and `serverAddress: <workspace address>` to the repo's
   `.swamp.yaml`.

No Nix change: the host serves every workspace a root admin resumes.

## Check it

```sh
swamp serve workspace list --server https://work-macbook.tail014d2.ts.net:8443
tail -f ~/Library/Logs/swamp/host.log
launchctl kill HUP gui/$(id -u)/org.nixos.swamp-serve-host       # reload every workspace's serve
launchctl kickstart -k gui/$(id -u)/org.nixos.swamp-serve-host  # restart the host
```

## Move it to the Mac mini

The Mac mini never sleeps, so it is the better home for schedules. Move `swamp.nix` to
`hosts/mac-mini`, copy `host.yaml`, the swamp-club key and `host-root`, and set up each
workspace's clone there as in "Add a workspace", copying its `.swamp/serve.yaml`, `serve.env` and
vault keys. Release the datastore through the old serve
(`swamp datastore release --server <old address>`), stop it, claim it through the new one, and
commit the new `serverAddress`. Every member signs in again.
