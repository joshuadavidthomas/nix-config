# Set up dev-vm (UTM + Niri)

`dev-vm` is a local `aarch64-linux` NixOS desktop VM running [Niri](https://github.com/YaLTeR/niri) inside [UTM](https://mac.getutm.app/) on Apple Silicon. It uses UTM's QEMU backend with Apple Hypervisor (`hvf`) and **VirGL 3D GPU acceleration (`virtio-gpu-gl-pci`)** — required because Niri skips 2D/software EGL renderers — shares `home/` with every other machine, signs commits through the 1Password desktop app and SSH agent inside Linux, and reads MonoLisa, Atuin, and the flake's GitHub/Rex tokens through `opnix`.

## What you need

- A Mac with this configuration applied (`rebuild` installs UTM via Homebrew)
- `/etc/opnix-token` on the Mac (put there by `rebuild`, `docs/secrets.md`)

## Automated setup (recommended)

Run the setup script from `~/.nix-config` on your Mac:

```sh
./scripts/setup-dev-vm.sh
```

It downloads the NixOS 26.11 minimal `aarch64-linux` ISO (cached in `~/.cache/dev-vm`), creates `dev-vm` in UTM using the QEMU backend (`hvf` hypervisor, `virtio-gpu-gl-pci` 3D VirGL Retina display with dynamic resolution, Shared Network, Intel HDA audio, SPICE clipboard sharing, and a 100 GiB disk), boots the ISO, automatically configures a temporary SSH key and reads the VM's IP over UTM's `ptty` serial console (with no manual input in UTM), runs `nixos-anywhere --build-on remote` with `/etc/opnix-token`, ejects the ISO, removes the installer `ptty` serial port, and boots straight into Niri.

Override defaults with environment variables if needed (for example `CPUS=6 MEMORY_MIB=16384 DISK_MIB=153600 ./scripts/setup-dev-vm.sh`, or `SKIP_INSTALL=1` to stop after creating and booting the VM).

## Manual setup (optional)

If you prefer creating the VM in UTM's UI by hand:

1. Download the [NixOS minimal ISO for `aarch64-linux`](https://nixos.org/download/#nixos-iso).
2. Open UTM and click **Create a New Virtual Machine** → **Virtualize** → **Linux** (leave **Use Apple Virtualization** **unchecked** so QEMU + VirGL is used).
3. Select the NixOS minimal `aarch64-linux` ISO as the **Boot ISO Image**.
4. Give it at least **4 CPUs**, **8192 MiB** (or **16384 MiB**) memory, and **64–100 GiB** of storage.
5. In the VM's settings before first boot:
   - **Display:** set **Emulated Display Card** to **`virtio-gpu-gl-pci`**, and keep **Retina Mode** and **Dynamic Resolution** on.
   - **Network:** set **Network Mode** to **Shared Network** so the VM gets a `192.168.64.x` IP reachable from the Mac.
   - **Sharing:** turn on **Clipboard Sharing**.
6. Boot from the ISO.
7. In the VM's installer console, set a temporary root password and note the VM's IP address:

   ```sh
   sudo passwd root
   ip -4 -brief address
   ```

8. From the Mac, in `~/.nix-config`, copy `/etc/opnix-token` and install with `nixos-anywhere` (`disko` formats `/dev/vda` via `modules/nixos/single-disk.nix`):

   ```sh
   extra=$(mktemp -d)
   trap 'rm -rf "$extra"' EXIT
   install -d -m 0755 "$extra/etc"
   install -m 0600 /etc/opnix-token "$extra/etc/opnix-token"

   nix run github:nix-community/nixos-anywhere -- \
     --flake .#dev-vm \
     --target-host root@<vm-ip> \
     --ssh-option IdentityAgent=none \
     --extra-files "$extra" \
     --build-on remote \
     --generate-hardware-config nixos-generate-config ./hosts/dev-vm/hardware-configuration.nix
   ```

9. Shut down the VM in UTM, **eject the NixOS ISO**, and start the VM again. Put UTM into a fullscreen macOS Space — `greetd` auto-logs `josh` straight into Niri.

## First login

1. Set a password for `josh` (optional, for `swaylock` / `tuigreet`):

   ```sh
   passwd
   ```

2. Open **1Password** (started silently at login, or `Mod+Space` → `1Password`):
   - Sign in to your account.
   - Turn on **Settings > Developer > Use the SSH agent** and **Integrate with 1Password CLI**.
   - Turn on **Settings > Browser > Connect with 1Password in the browser** for Chromium.
3. Verify SSH and git signing in Foot (`Mod+Return`):

   ```sh
   ssh-add -l
   ssh -T git@github.com
   gh auth login
   ```

4. Check that `opnix` fetched MonoLisa, Atuin, and the Nix tokens:

   ```sh
   systemctl status opnix-secrets nix-credentials
   atuin status
   fc-list | grep -i monolisa
   ```

5. Apply future changes from `~/.nix-config`:

   ```sh
   rebuild
   ```

## Desktop & keybinds

`hosts/dev-vm/niri.kdl` maps **Caps Lock → Escape**, leaves **natural scrolling off**, and styles Foot, Fuzzel, Waybar, and Mako in **TokyoNight Moon** with **MonoLisa**:

| Keybind | Action |
| --- | --- |
| `Mod+Return` | Open Foot terminal (`fish`; `rex` CLI and local `services.rex` server are ready) |
| `Mod+Space` / `Mod+D` | Fuzzel app launcher |
| `Mod+B` | Chromium (Wayland native) |
| `Mod+E` | Zed |
| `Mod+H/J/K/L` | Focus columns and windows |
| `Mod+Shift+H/J/K/L` | Move columns and windows |
| `Mod+R` / `Mod+F` | Cycle column width / maximize column |
| `Mod+O` | Overview |
| `Mod+1..9` | Switch workspaces |
| `Mod+Q` | Close window |
| `Mod+Shift+Slash` | Show Niri's full hotkey overlay |

## Notes

- **Rex on Linux:** Superlogical does not ship a native Linux GUI client yet. `hosts/dev-vm/home.nix` enables `programs.rex` and `services.rex` (with lingering on so sessions survive logouts), so `rex` works inside Foot and via the Rex web client or Rex for Mac.
- **Why QEMU instead of Apple Virtualization:** Niri rejects software EGL renderers (`!egl_device.is_software()`), and Apple Virtualization only provides a 2D `virtio-gpu`. UTM's QEMU backend still uses Apple Hypervisor (`hvf`) for native ARM64 virtualization speed while exposing `virtio-gpu-gl-pci` (VirGL 3D via ANGLE/Metal).
- **`x86_64-linux` binaries:** `boot.binfmt.emulatedSystems = [ "x86_64-linux" ];` enables transparent `x86_64-linux` binary execution and Nix builds inside the ARM64 VM.
