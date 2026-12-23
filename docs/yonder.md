# yonder on the lab boxes

Each lab box runs yonderd, the daemon of [yonder](https://github.com/joshuadavidthomas/yonder.dev),
from yonder's NixOS module (`hosts/lab-1`). With `services.yonder.localBinaries`, a box runs
the yonderd that yonder's `tests/lab/deploy.sh` put in `/var/lib/yonder-bin`, and the version
pinned in `flake.lock` when nothing is there. Before yonder's module made its state directory
root's alone, that directory was `/var/lib/yonder/bin`; nothing reads it now.

All three lab configurations pass `--experimental-sparse-pauses` through
`services.yonder.extraFlags`. The flag takes effect with each host's rc20 rebuild.
It saves memory snapshots as sparse files, writing only pages Firecracker marks dirty.

The `.internal` resolver is not in yonderd. It runs in its own units from the same module:
systemd listens on `10.86.0.53:53`, UDP and TCP, in `yonder-resolver.socket`, and passes the
sockets to `yonder-resolver.service`, which runs as the system user `yonder-resolver`, with no
capabilities. It reads only the names file that yonderd writes in `/run/yonder/resolver`. A
guest's query for a name outside `.internal` it forwards to 1.1.1.1, then 9.9.9.9 (the module's
`services.yonder.dns`), the only addresses its unit may send to; the host and tailnet devices
are refused such names. Before 2026-10-27 it refused them for guests too, and pnpm 12, which does
not move on to the guest's next server, could not install anything in an orb. yonderd runs with `--resolver-listen none --resolver-group
yonder-resolver`, flags that an older yonderd does not have, so the module and the package
come from the same yonder commit: one bump of the `yonder` input moves both.

Guests' calls to their host are not in yonderd either. `yonder-connect.service`, from the
same module, runs `yonderd connect` as the system user `yonder-connect`, with no capabilities
and no address of a box, a guest, the tailnet or the LAN. It dials yonderd's control socket in
`/run/yonder/connect`, and yonderd runs with `--connect-group yonder-connect`. A yonderd in
`/var/lib/yonder-bin` older than that flag stops yonderd from starting (see
[If it stops](#if-it-stops)).

Each box sets `services.yonder.cpuOvercommit = 2`: its machines may reserve two vCPUs per
host CPU (lab-1 24, lab-2 and lab-3 16 each). Memory and disk are never overcommitted, so
memory is what fills a box first. Before 2026-10-27 the ratio was 1, and the three boxes fit
four 4-vCPU orbs in all.

All three boxes serve their machines' disks from the block store (`services.yonder.servedDir
= "/var/lib/yonder-served"`), lab-2 and lab-3 from 2026-11-05 and lab-1 from 2026-11-06: a new machine's disk is an E2B-format disk the
box reads over NBD from R2 through URLs the coordinator signs, and a pause publishes it as a
checkpoint instead of exporting a gzip. The module loads `nbd` with `nbds_max=0 max_part=0`
and adds udev rules that keep the host's own storage stack off the NBD devices. A machine made
on loop disks before the switch keeps them.

The 2026-11-07 pin supports live checkpoints. A plain checkpoint freezes the guest
filesystem, cuts its disk and thaws it before upload. An Amp pause freezes the filesystem,
pauses Firecracker, stores the cut and stops the VM without resuming it. Resume can restore
the disk on another host, but does not preserve memory or processes. A guest without a
working freeze listener takes the existing stop/checkpoint fallback during Amp pause.

The block worker keeps Objects read-only. It exports a publication into its private queue,
and the host checks and uploads those bytes. Only bounded, root-owned metadata enters
Objects. Admission reserves the worst-case staging space and 132 MiB of host metadata,
so a 20 GiB served disk charges 41 GiB. Older, smaller queue files are refused rather than
silently resized. Daemon recovery counts allocated served queues as yonder's reserved space,
so their allocation is not charged twice after a restart.

All three lab hosts applied this pin on 2026-11-07, one at a time, lab-3 first.
Their daemon, connector and resolver run from the pinned Nix package, and
`/var/lib/yonder/platform` points directly to the pinned platform in `/nix/store`.
The temporary `/var/lib/yonder-bin` binaries and platform-link overrides are gone.
Canary VMs survived the service restarts, and fresh VMs booted with the guest freeze
service active. The production coordinator was already on the verified build and was
not redeployed during this rollout.

The 2026-11-08 pin (a35357d) runs each VM's Firecracker under AWS's jailer, in a network
namespace of its own. The module's `services.yonder.firecracker` is now AWS's static
Firecracker 1.16.2 with `jailer` beside it, which fixes CVE-2026-122192. yonderd refuses to
start with a dynamically linked Firecracker or one without a jailer next to it, so nix-config
must not set that option to nixpkgs' `firecracker`. A rebuild restarts only yonderd: a running
VM keeps its old unit until it next starts. lab-3 ran a wrapper from `/var/lib/yonder-bin` for a
while; it was removed before the 4a655a2 pin, and no box runs anything from there.

The 2026-11-10 pin (5c27e42) gives every machine a local root disk: the guest writes to
dm-era over dm-clone over files in its machine's directory, and the NBD worker only serves the
image's or checkpoint's base for blocks not yet copied. The served directory is no longer
optional (`services.yonder.servedDir` defaults to `/var/lib/yonder-served`), and the module puts
lvm2's `dmsetup` and thin-provisioning-tools' `era_invalidate` on yonderd's PATH. It adds
`yonder-clean`, a oneshot unit whose stop runs `yonderd close-disks` at shutdown, so a clean
reboot keeps every write; after an unclean one a root disk rolls back to its last checkpoint,
and volumes are the durable storage. This build applies host database migrations 0017 and
0018, which older builds refuse, so going back past it needs the database from before.

The 2026-11-10 pin (4a655a2) closes yonder's local write path milestone on the same module and
schema (no new migration, so going back to 5c27e42 is safe). A storage stop now disconnects a
dead worker's export before it kills the VM, clone regions are 4 KiB, a close whose flush of the
era device fails puts the disk back to its last checkpoint, and `machine inspect` says a write
did not reach the disk rather than an unclean host boot. lab-3's `/var/lib/yonder-bin` was
emptied before this pin's rebuild, so its wrapper runs the pinned package like the other boxes.

From 2026-11-11 the input names a release tag, not a branch: `yonder.url =
"github:joshuadavidthomas/yonder.dev/v0.1.0-rc1"`, yonder's first cut release
(`wiki/designs/releases.md`). The lab runs only cut releases; a new one moves the tag in
`flake.nix` and `nix flake update yonder` locks its commit (e62d44a for v0.1.0-rc1). The fetch is
the same `github` fetcher with the boxes' existing GitHub token, so a tag needs no other
credential. v0.1.0-rc1 is 4a655a2's module and schema plus the release identity: a box reports
its release, and the coordinator (deployed from the same tag on 2026-11-11) refuses a box on a
newer release than its own. The boxes moved one at a time, lab-3, lab-2, lab-1.

The pin moved to `v0.1.0-rc2` (ea18cf5) the same day, after the coordinator was deployed from
that tag with orbs on. For a box rc2 is rc1 with a new release string: yonderd, the module and
the schema are unchanged; the orb controller now calls the fleet as the operator with no orbs
token. Same fetcher, same token, same order: lab-3, lab-2, lab-1.

The pin moved to `v0.1.0-rc3` (a9c4efe) on 2026-11-11, right after the coordinator was
deployed from that tag. rc3 adds suspend with memory: a box reports `suspend=yes`, and warm
slots stay off (`slots=no`) because no box sets `--slot-cap-gib`. The host ledger gains
migrations 0019 and 0020, and rc2's yonderd refuses to start on the result, so
`nixos-rebuild switch --rollback` alone does not take a box back to rc2; yonder's
`wiki/plans/release-rc3.md` ("Backing a box out") gives the back-out.

On 2026-11-12 lab-3 alone turned warm slots on with `--slot-cap-gib 18` (Josh: "18 GiB on
lab-3"), in its `extraFlags`, for step 2's kill tests: it reports `slots=yes`, and a pause of
an orb there keeps up to 18 GiB of guest memory on its disk for a resume. lab-1 and lab-2
still set no cap and report `slots=no`.

The pin moved to `v0.1.0-rc4` (a884cc7) on 2026-11-12, right after the coordinator was
deployed from that tag. rc4 carries suspend step 2's kill-test fixes and a static modprobe on
the platform's modules drive, so each box's platform store path changes: warm slots and
in-place suspends taken on rc3 boot cold after the rebuild, and lab-3's slots are dropped when
yonderd starts. The host ledger does not migrate (it stays at version 20), so `nixos-rebuild
switch --rollback` takes a box back to rc3. lab-3 keeps `--slot-cap-gib 18`. Order: lab-3,
lab-1, lab-2 (yonder's `wiki/plans/release-rc4.md`).

The pin moved to `v0.1.0-rc5` on 2026-11-13, right after the coordinator was deployed from
that tag. rc5 turns warm slots on by default (`services.yonder.slots`, true unless set to
false, which passes `--no-slots`; `--slot-cap-gib 0` is now no cap): lab-1 and lab-2 start
keeping slots with no cap, and lab-3 keeps `--slot-cap-gib 18`. Kept memory is restored when
the guest kernel release and the hash of `modules.ext4` match, so it survives a release that
changes only yonderd; records written by rc4 are dropped once. The image cache with no
`--image-cache-gib` is half the disk headroom (lab-1: about 22.9 GiB). yonderd refuses to start
without nbd, with zero intervals, or with a coordinator URL and no token on a box that has not
enrolled. The coordinator now updates a box's detected labels (`arch`, `os`, `kvm`, `suspend`,
`slots`) at each registration. No ledger migration, so `nixos-rebuild switch --rollback` takes
a box back to rc4. Order: lab-3, lab-1, lab-2 (yonder's `wiki/plans/release-rc5.md`).

The pin moved to `v0.1.0-rc6` on 2026-11-13, right after the coordinator was deployed from
that tag. rc6 lets an orb's pause keep its memory when the guest has used all its RAM: for the
memory snapshot alone yonderd lifts the VM unit's `MemoryMax` and `MemoryHigh` at runtime
(`systemctl set-property --runtime`) so the memory file's page cache fits, and puts the ledger's
limits back once the files are synced. One machine's running checkpoint no longer fails the
host's reconcile pass. The coordinator now also follows a box's detected labels from each
report, so `suspend` and `slots` show without a re-registration. No ledger migration, so
`nixos-rebuild switch --rollback` takes a box back to rc5. Order: lab-3, lab-1, lab-2 (yonder's
`wiki/plans/release-rc6.md`).

The pin moved to `v0.1.0-rc7` on 2026-11-14, right after the coordinator was deployed from
that tag. rc7 changes how a served disk hydrates: the disk worker answers NBD reads
concurrently, and dm-clone keeps 4,096 regions (16 MiB) in flight in copies of 512, against 32
and 16, which took a fork's hydration from R2 from about 11 to about 74 MiB/s on lab-3. The
worker marks dm-clone's copy as background hydration, so the host's fetch queue serves a guest's
own reads first. A machine running at the rebuild keeps its worker and its dm-clone table until
it is hydrated or stops. No ledger migration, so `nixos-rebuild switch --rollback` takes a box
back to rc6, and rc6 adopts a machine rc7 started. Order: lab-3, lab-1, lab-2 (yonder's
`wiki/plans/release-rc7.md`).

The pin moved to `v0.1.0-rc8` on 2026-11-14, right after the coordinator was deployed from
that tag. rc8 builds the platform's modules drive (`modules.ext4`) to the same bytes on any
builder: mke2fs's directory hash seed is fixed to the image's UUID. Kept memory is restored only
onto the same drive bytes, so this rebuild changes each box's drive once and drops every warm
slot and every machine suspended in place, which then boot cold; after it, a box that collects
the drive and builds it again keeps memory. No ledger migration, so `nixos-rebuild switch
--rollback --no-reexec` takes a box back to rc7 (`--no-reexec`: a flake-built box has no
`<nixos-config>`). Order: lab-3, lab-1, lab-2 (yonder's `wiki/plans/release-rc8.md`).

From v0.1.0-rc9 a yonder release is an annotated tag on a commit of yonder's `main`, with no
`VERSION` file, so a Nix build of the tag learns its commit but not its name. `overlay.nix` reads
the name from `flake.lock` (`nodes.yonder.original.ref`, written by `nix flake lock` from the
tag in `flake.nix`) and passes it to yonder's package, `pkgs.yonder`; each lab box sets
`services.yonder.package = pkgs.yonder`, and the Mac's CLI is the same package. A release before
rc9 takes no name and is used as it is, so this changes nothing the boxes build until the pin
moves to rc9. Moving the pin stays one line in `flake.nix` and `nix flake update yonder`.

The pin moved to `v0.1.0-rc9` on 2026-11-15, right after the coordinator was deployed from
that tag, the first release cut as a tag on yonder's `main`; the boxes report it by the name
`overlay.nix` reads from `flake.lock`. rc9's disk worker records only a guest's own boot reads
and prefetches that order on the first boot of a fork of a checkpoint that carries one. The
platform and its modules drive do not change, so a rebuild keeps every warm slot and every
machine suspended in place. A machine running at the rebuild keeps its old worker until it is
hydrated or stops. No ledger migration, so `nixos-rebuild switch --rollback --no-reexec` takes a
box back to rc8. Order: lab-3, lab-1, lab-2 (yonder's `wiki/plans/release-rc9.md`).

The pin moved to `v0.1.0-rc10` on 2026-11-16, right after the coordinator was deployed from
that tag. rc10 moves yonderd and the `yonder` CLI to GNU-style flags: they take `--long` flags
only, and a single-dash one such as `-vmm` exits 2. The module passes its flags with two dashes,
and lab-2's and lab-3's `extraFlags` changed to two dashes in the same commit as the pin. rc9's
yonderd takes both forms, so `nixos-rebuild switch --rollback --no-reexec` still takes a box
back to rc9 with these flags. No ledger migration. The platform's modules drive does not
change, so a rebuild keeps warm slots and machines suspended in place. Order: lab-3, lab-1,
lab-2 (yonder's `wiki/plans/release-rc10.md`).

The pin moved to `v0.1.0-rc11` on 2026-11-17, right after the coordinator was deployed from
that tag. rc11 moves a box's capacity in its report under a `capacity` key, and the
coordinator drops a warm slot whose checkpoint row it deleted, through a new host route
(`DELETE /v1/host/slots/{name}/{checkpoint}`). The coordinator moves first: it still reads an
rc10 box's report for one release, and an rc10 box answers the new route with a 404 and keeps
its slots. An rc11 box's report is dropped by an rc10 coordinator, so once a box has moved, back
the box out before the coordinator. No ledger migration, so `nixos-rebuild switch --rollback
--no-reexec` takes a box back to rc10. Order: lab-3, lab-1, lab-2 (yonder's
`wiki/plans/release-rc11.md`).

The pin moved to `v0.1.0-rc12` on 2026-11-18: placement by offers, and a balloon on every new
VM. What it changes, and the order its deploy takes, are in its release notes:
<https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc12>.

The pin moved to `v0.1.0-rc13` on 2026-11-18: the boot's reads recorded as runs, and a warm
resume that keeps its drives and clock. What it changes, and the order its deploy takes, are
in its release notes:
<https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc13>.

The pin moved to `v0.1.0-rc14` on 2026-11-19: capacity read live from the host, and the boot's
read waits counted. What it changes, and the order its deploy takes, are in its release notes:
<https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc14>.

The pin moved to `v0.1.0-rc15` on 2026-11-27: machines that live through a slow store, and the
operator sees it. What it changes, and the order its deploy takes, are in its release notes:
<https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc15>.

The pin moved to `v0.1.0-rc16` on 2026-12-12: an earlier look at a new orb and more time to
finish saving memory. What it changes, and the order its deploy takes, are in its release
notes: <https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc16>.

The pin moved to `v0.1.0-rc17` on 2026-12-13: a stable gateway after a wake and less waiting
on new threads. What it changes, and the order its deploy takes, are in its release notes:
<https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc17>.

The pin moved to `v0.1.0-rc18` on 2026-12-13: give memory saves more disk time and keep Go on
project starts. What it changes, and the order its deploy takes, are in its release notes:
<https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc18>.

The pin moved to `v0.1.0-rc19` on 2026-12-13: keep the host responsive during memory saves and
deliver fresh values sooner. What it changes, and the order its deploy takes, are in its
release notes: <https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc19>.

The pin moved to `v0.1.0-rc20` on 2026-12-14: sparse and rebased diff memory pauses, faster
wake detection, and claim diagnostics. What it changes, and the order its deploy takes, are in
its release notes: <https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc20>.

The pin moved to `v0.1.0-rc21` on 2026-12-23: a paused machine leaves its host and wakes on
any host with room. What it changes, and the order its deploy takes, are in its release notes:
<https://github.com/joshuadavidthomas/yonder.dev/releases/tag/v0.1.0-rc21>.

From 2026-11-06 a box pulls machine images from public registries by digest (anonymous HTTPS)
and caches them under `/var/lib/yonder/images/oci`. yonderd caps that cache at 10% of the state
filesystem, and lab-2's and lab-3's are 234 GiB, so both set
`services.yonder.extraFlags = [ "--image-cache-gib" "20" ]`; lab-1 sets none, which is half
the headroom since rc5 (32 GiB before).
Orbs place only on boxes labelled `disks=served` (`yonder node label <box> disks=served`):
all three, lab-1 from 2026-11-06.

The three lab boxes are members of one fabric. yonder's coordinator on Cloudflare, a Durable
Object at `https://yonder.joshthomas.dev`, coordinates it. Each box dials out to it
(`services.yonder.coordinatorUrl`).

The guest images are not in this flake. yonder's `tests/lab/deploy.sh images` builds them on
each box and links `/var/lib/yonder/images/<name>` to the build in the Nix store. Since yonder
56d42d2 a machine records the build it was made from and boots that build after its image is
rebuilt, through a link yonderd keeps in `/var/lib/yonder/images/.builds`. `deploy.sh` keeps
each build alive with its own GC root in `/nix/var/nix/gcroots/yonder-images`. Removing one
leaves the machines made from that build unable to boot.

## The files on each box

Two files are placed on each lab box by hand. They are not in the Nix store or in git. Each
is owned by root, mode 0600.

| File | What it holds | Who reads it |
| --- | --- | --- |
| `/etc/yonder/coordinator.env` | `YONDER_COORDINATOR_TOKEN`, and the box's own Cloudflare Access service token: `YONDER_ACCESS_CLIENT_ID` and `YONDER_ACCESS_CLIENT_SECRET` | yonderd only (`services.yonder.environmentFile`) |
| `/etc/yonder/secrets.env` | `KEY=VALUE` lines for the guests, for example `SSH_AUTHORIZED_KEY_MAC` | yonderd gives every line to every guest VM |

Keep the coordinator's tokens out of `secrets.env`: every guest would get them.

yonderd does not start without `coordinator.env`. yonder's `coordinator/alchemy.run.ts` writes
one for each box. To put it on a box:

```sh
ssh lab-2 'sudo install -d -m 0755 /etc/yonder && sudo install -m 0600 /dev/stdin /etc/yonder/coordinator.env' < lab-2.env
```

The boxes moved to it from yonder's old coordinator, a Fly Machine on the tailnet, on
2026-10-16, with a one-time script (`scripts/yonder-move.sh`, removed afterwards; it is in
the git history).

## The CLI on the Mac

The Mac gets the `yonder` CLI from the same pinned input as the boxes (`modules/darwin/home.nix`),
so `rebuild` after a bump of `yonder` moves it too. To work the whole fabric, it reads the
coordinator from `~/.config/yonder/config`, mode 0600, placed by hand like the boxes' files:

```sh
YONDER_COORDINATOR_URL=https://yonder.joshthomas.dev
YONDER_COORDINATOR_TOKEN=...
YONDER_ACCESS_CLIENT_ID=...
YONDER_ACCESS_CLIENT_SECRET=...
```

Without it, `yonder --ssh lab-1 machine list` works one box over SSH, through the box's socket.
That needs `josh` in the box's `yonder` group, which nix-config does not add.

## Moving a box to the resolver's own units (once)

yonder's `tests/lab/resolver-unit.sh` ran the resolver's units on each box before nix-config
took them: copies under `/run/systemd/system`, which hide the module's units in `/etc`, and a
drop-in `/run/systemd/system/yonderd.service.d/resolver.conf` that gives yonderd the
resolver's flags. Until then yonderd ran from `/var/lib/yonder/bin`, where `deploy.sh` put
it, and the script's copy in `/var/lib/yonder-bin` ran only the resolver. After the move the
module's wrapper runs that copy, which may be older than the box's `host.db`. So remove the
copy too, and the box runs the pinned package. The `yonder-resolver` user and group that the
script made with `useradd` stay: NixOS's user activation keeps an existing user's UID and
group's GID, and sets the declared home and shell.

One box at a time, from the Mac:

```sh
ssh lab-1 'sudo yonder status'   # build and executable, to compare after
ssh lab-1 'sudo systemctl stop yonder-resolver.socket yonder-resolver.service; sudo rm -f /run/systemd/system/yonder-resolver.socket /run/systemd/system/yonder-resolver.service /run/systemd/system/yonderd.service.d/resolver.conf /var/lib/yonder-bin/yonderd /var/lib/yonder-bin/yonder; sudo systemctl daemon-reload'
ssh lab-1 rebuild
```

`.internal` does not answer on the box between the last two. yonderd keeps running; if it
restarts before the apply, it runs from `/var/lib/yonder/bin` with the resolver inside it,
so keep that directory until the box has moved. Then on the box:

- `sudo yonder status`: up, with the pinned build, from `/nix/store`
- `systemctl status yonder-resolver.socket`: active (listening), on `10.86.0.53:53`, datagram
  and stream, loaded from `/etc/systemd/system`
- `getent hosts db.internal`: an address

Then `sudo rm -rf /var/lib/yonder/bin`, which nothing reads now.

## If it stops

| What you see in `journalctl -u yonderd` | Cause | Action |
| --- | --- | --- |
| `Failed to load environment files` (systemd) | No `/etc/yonder/coordinator.env` | [The files on each box](#the-files-on-each-box) |
| `flag provided but not defined: -coordinator-url`, `-resolver-listen` or `-connect-group` | `deploy.sh` put a yonderd older than the module in `/var/lib/yonder-bin` | Ship a newer one with yonder's `deploy.sh`, or go back to the pinned one with `deploy.sh revert` |
| `unknown shorthand flag: 'v' in -vmm`, or another single-dash flag | A yonderd from after the move to Cobra (`--long` flags only) runs under a module or `extraFlags` that still pass `-flag`s, as when `deploy.sh` puts a new yonderd under an older pin | Pin a release whose module passes `--flags`, with `--flags` in `extraFlags`; or take the binaries out of `/var/lib/yonder-bin` |
| `database schema version N is newer than this binary (M)` | A newer yonderd (a later pin, or `deploy.sh`) migrated `/var/lib/yonder/host.db`; host migrations only go forward | Run a yonderd at least that new: bump the pin, or ship one with `deploy.sh`. Going back to an older pin needs the database from before the migration |

| What you see | Cause | Action |
| --- | --- | --- |
| `getent hosts <name>.internal` finds nothing, and `systemctl status yonder-resolver.socket` is not `active (listening)` | The socket is stopped, or units under `/run/systemd/system` hide the module's (yonder's `tests/lab/resolver-unit.sh` puts them there) | `systemctl cat yonder-resolver.socket` shows which file is loaded. Remove the ones under `/run` (`resolver-unit.sh revert`), then `systemctl start yonder-resolver.socket` |
