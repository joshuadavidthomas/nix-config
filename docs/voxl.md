# voxl on the Mac mini

The Mac mini runs headless and streams its desktop to any browser over Tailscale using
[voxl](https://github.com/tembo/voxl) (`hosts/mac-mini/voxl.nix`, `pkgs/voxl.nix`).

Reach it from any device on the tailnet at:

```text
https://macmini.tail014d2.ts.net:6901
```

## How it is wired

- **Package (`pkgs/voxl.nix`):** built from source pinned to a `main` commit past `v0.4.0` so it
  includes PR #122 (waking a sleeping display instead of crash-looping under launchd), linked
  against voxl's patched `x264` (~40% faster encoding on unchanged regions).
- **Virtual 60 Hz HiDPI display (`hosts/mac-mini/voxl-display.m`, `org.nixos.voxl-display`):**
  a small Objective-C LaunchAgent using macOS's `CGVirtualDisplay` API. It registers a virtual
  **Voxl Display** (fixed vendor/product/serial so macOS remembers Main Display placement) with
  ~50 60 Hz HiDPI (2x Retina) modes covering 16:10, MacBook Pro 14"/16" fullscreen and
  windowed-browser viewports, 16:9, and split-screen layouts, and defaults to `1512x945` HiDPI
  on startup. Logs go to `~/Library/Logs/voxl-display.log`.
- **App bundle (`/Applications/Voxl.app`):** `system.activationScripts.applications` copies the
  Nix-built `voxl` binary into a minimal `LSUIElement` `.app` bundle (`io.tembo.voxl`) and
  ad-hoc signs it before launchd starts, skipping the copy when the Nix store path has not
  changed. Running from a fixed bundle instead of a `/nix/store/<hash>` path keeps macOS Screen
  Recording and Accessibility permissions intact across unrelated `rebuild`s and gives System
  Settings a clean **Voxl** entry.
- **LaunchAgent (`org.nixos.voxl`):** a `nix-darwin` `launchd.user.agents` unit running directly
  inside `josh`'s Aqua GUI session (`RunAtLoad`, `KeepAlive`, `ThrottleInterval = 2`, no
  `/bin/sh` wrapper so macOS TCC attributes permissions directly to `Voxl.app`). Logs go to
  `~/Library/Logs/voxl.log`.
- **Flags:** binds `127.0.0.1:6901`, disables built-in auth (`--enable-basic-auth=false`,
  relying on Tailscale tailnet access), allows `macmini.tail014d2.ts.net`
  (`--allowed-hosts`), enables dynamic browser-fit resizing (`--enable-resize=true`) at true 2x
  Retina (`--capture-scale=2`, `--max-capture-pixels=11000000`), uses 4 x264 threads
  (`--encoder-threads=4`, matching the M4's 4 performance cores), and enables browser microphone
  passthrough (`--microphone-enabled=true`).
- **HTTPS (`tailscale serve`):** browsers only enable WebCodecs on `localhost` or HTTPS.
  `home.activation.voxlTailscaleServe` runs
  `tailscale serve --bg --yes --https=6901 http://127.0.0.1:6901`.
- **Microphone (`blackhole-2ch`):** installed as a Homebrew cask in `hosts/mac-mini/voxl.nix`.
  voxl automatically picks BlackHole 2ch as its microphone sink; pick **BlackHole 2ch** as the
  input device in macOS apps that should hear your remote browser mic.
- **Headless power & Dock (`hosts/mac-mini/default.nix`):** `power.sleep.display = "never"` and
  `power.sleep.computer = "never"` keep the display awake so ScreenCaptureKit never drops, and
  `system.defaults.dock.orientation = "left"` keeps the remote Dock off the bottom edge so it
  does not clash with a local MacBook's auto-hidden Dock. FileVault stays Off and automatic
  login stays set to `josh` so a reboot brings the GUI session, `voxl-display`, Tailscale, and
  `voxl` back up with no keyboard or monitor.

## First-time setup

1. Apply the configuration:

   ```sh
   rebuild
   ```

2. Grant macOS privacy permissions to **`/Applications/Voxl.app`**:
   - **System Settings > Privacy & Security > Screen & System Audio Recording** → click `+`,
     add `/Applications/Voxl.app`, and toggle it **On**.
   - **System Settings > Privacy & Security > Accessibility** → click `+`, add
     `/Applications/Voxl.app`, and toggle it **On**.

3. If a physical monitor or HDMI dummy plug is still attached, either unplug it or set **Voxl
   Display** as the **Main Display** in **System Settings > Displays** (or switch to it from
   voxl's toolbar Display picker), then restart `voxl` so it captures **Voxl Display**:

   ```sh
   launchctl kickstart -k "gui/$(id -u)/org.nixos.voxl"
   ```

4. Check the logs and test the stream from another device on the tailnet at
   `https://macmini.tail014d2.ts.net:6901`:

   ```sh
   tail -n 30 ~/Library/Logs/voxl-display.log ~/Library/Logs/voxl.log
   ```

5. *(Recommended safety net)* Keep **Remote Management** (or **Screen Sharing**) enabled in
   **System Settings > General > Sharing** so you still have a GUI fallback over Tailscale if an
   OS update or `voxl` binary update ever resets TCC permissions.

6. Reboot once so **BlackHole 2ch** loads in CoreAudio, and verify
   `https://macmini.tail014d2.ts.net:6901` comes right back up.

## After a `voxl` binary update

When `pkgs/voxl.nix` (or its `nixpkgs-unstable` toolchain) changes and `rebuild` replaces
`/Applications/Voxl.app/Contents/MacOS/voxl`, macOS may invalidate the ad-hoc signature's TCC
grant. If the stream stops capturing after an update, check `~/Library/Logs/voxl.log` for a
Screen Recording error, toggle **Voxl** off and back on under **Screen & System Audio Recording**
and **Accessibility**, and restart the agent:

```sh
launchctl kickstart -k "gui/$(id -u)/org.nixos.voxl"
```
