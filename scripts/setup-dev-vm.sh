#!/usr/bin/env bash
# scripts/setup-dev-vm.sh: create the local aarch64-linux NixOS Niri VM (`dev-vm`) in UTM
# (QEMU with Apple Hypervisor + VirGL 3D GPU acceleration + Retina display) and install it
# hands-free with nixos-anywhere over UTM's ptty serial port (docs/new-dev-vm.md). Run from
# the Mac after `rebuild` has installed UTM.
#
# Environment overrides:
#   VM_NAME         UTM VM name (default: dev-vm)
#   CPUS            vCPU count (default: 4)
#   MEMORY_MIB      RAM in MiB (default: 16384 on >=32 GiB Macs, else 8192)
#   DISK_MIB        virtual disk size in MiB (default: 102400 = 100 GiB)
#   ISO_URL         NixOS minimal aarch64-linux ISO URL
#   SKIP_INSTALL=1  only create/configure the UTM VM and boot the ISO
#   RESET=1         delete any existing VM with the same name and start fresh
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" || "$(uname -m)" != "arm64" ]]; then
	echo "setup-dev-vm: requires an Apple Silicon Mac" >&2
	exit 1
fi

if [[ ! -d "/Applications/UTM.app" ]]; then
	echo "setup-dev-vm: /Applications/UTM.app not found; run 'rebuild' first to install UTM" >&2
	exit 1
fi

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
utmctl="/Applications/UTM.app/Contents/MacOS/utmctl"

VM_NAME=${VM_NAME:-dev-vm}
CPUS=${CPUS:-4}
host_ram_bytes=$(sysctl -n hw.memsize)
default_mem=8192
if (( host_ram_bytes >= 34359738368 )); then
	default_mem=16384
fi
MEMORY_MIB=${MEMORY_MIB:-$default_mem}
DISK_MIB=${DISK_MIB:-102400}
ISO_URL=${ISO_URL:-https://channels.nixos.org/nixos-26.11/latest-nixos-minimal-aarch64-linux.iso}
SKIP_INSTALL=${SKIP_INSTALL:-0}
RESET=${RESET:-0}

iso_dir="${XDG_CACHE_HOME:-$HOME/.cache}/dev-vm"
iso_path="$iso_dir/nixos-minimal-aarch64-linux.iso"
mkdir -p "$iso_dir"

if [[ ! -s "$iso_path" ]]; then
	echo "Downloading NixOS minimal aarch64-linux ISO..."
	curl -fL --progress-bar -o "$iso_path.part" "$ISO_URL"
	mv "$iso_path.part" "$iso_path"
else
	echo "Using cached ISO: $iso_path"
fi

wait_for_utm() {
	for _ in $(seq 1 30); do
		if osascript -e 'tell application "UTM" to get UTM version' >/dev/null 2>&1; then
			return 0
		fi
		sleep 0.5
	done
	echo "setup-dev-vm: UTM did not respond to AppleScript" >&2
	exit 1
}

quit_utm() {
	osascript -e 'tell application "UTM" to quit' >/dev/null 2>&1 || true
	for _ in $(seq 1 30); do
		if ! pgrep -x UTM >/dev/null 2>&1; then
			return 0
		fi
		sleep 0.5
	done
}

if [[ "$RESET" == "1" ]]; then
	echo "RESET=1: removing any existing '$VM_NAME' VM..."
	"$utmctl" stop "$VM_NAME" --force >/dev/null 2>&1 || true
	"$utmctl" delete "$VM_NAME" >/dev/null 2>&1 || true
	quit_utm
	rm -rf "$HOME/Library/Containers/com.utmapp.UTM/Data/Documents/${VM_NAME}.utm"
fi

open -g -a UTM
wait_for_utm

get_vm_bundle() {
	osascript - "$VM_NAME" <<'EOF' || true
on run argv
	set vmName to item 1 of argv
	tell application "UTM"
		if exists virtual machine named vmName then
			set f to file of virtual machine named vmName
			return POSIX path of f
		end if
	end tell
end run
EOF
}

vm_bundle=$(get_vm_bundle)
# If UTM has an in-memory ghost entry whose bundle was deleted from disk, restart UTM to clear it.
if [[ -n "$vm_bundle" && ! -d "$vm_bundle" ]]; then
	echo "Clearing stale UTM entry for '$VM_NAME'..."
	quit_utm
	open -g -a UTM
	wait_for_utm
	vm_bundle=$(get_vm_bundle)
fi

if [[ -z "$vm_bundle" ]]; then
	echo "Creating UTM QEMU+VirGL VM '$VM_NAME' (${CPUS} vCPUs, ${MEMORY_MIB} MiB RAM, ${DISK_MIB} MiB disk)..."
	vm_bundle=$(osascript - "$VM_NAME" "$CPUS" "$MEMORY_MIB" "$DISK_MIB" "$iso_path" <<'EOF'
on run argv
	set vmName to item 1 of argv
	set cpuCount to (item 2 of argv) as integer
	set memSize to (item 3 of argv) as integer
	set diskSize to (item 4 of argv) as integer
	set isoFile to POSIX file (item 5 of argv)
	tell application "UTM"
		set vm to make new virtual machine with properties {backend:qemu, configuration:{name:vmName, icon:"linux", architecture:"aarch64", cpu cores:cpuCount, memory:memSize, displays:{{hardware:"virtio-gpu-gl-pci", dynamic resolution:true}}, drives:{{removable:true, source:isoFile}, {guest size:diskSize}}}}
		set f to file of vm
		return POSIX path of f
	end tell
end run
EOF
	)

	# Quit UTM before patching config.plist so UTM reloads our settings cleanly.
	quit_utm

	plist="$vm_bundle/config.plist"
	echo "Enabling VirGL Retina display, Shared Network, SPICE clipboard, and audio in $plist..."
	python3 - "$plist" <<'EOF'
import plistlib, sys

path = sys.argv[1]
with open(path, "rb") as f:
    cfg = plistlib.load(f)

qemu = cfg.setdefault("QEMU", {})
qemu["Hypervisor"] = True
qemu["UEFIBoot"] = True
qemu["BalloonDevice"] = True
qemu["RNGDevice"] = True

displays = cfg.get("Display", [])
if displays:
    displays[0]["Hardware"] = "virtio-gpu-gl-pci"
    displays[0]["DynamicResolution"] = True
    displays[0]["UpscalingFilter"] = "Linear"
    displays[0]["DownscalingFilter"] = "Linear"
    displays[0]["NativeResolution"] = True
else:
    cfg["Display"] = [{
        "Hardware": "virtio-gpu-gl-pci",
        "DynamicResolution": True,
        "UpscalingFilter": "Linear",
        "DownscalingFilter": "Linear",
        "NativeResolution": True,
    }]

cfg["Sound"] = [{"Hardware": "intel-hda"}]

sharing = cfg.setdefault("Sharing", {})
sharing["ClipboardSharing"] = True

networks = cfg.get("Network", [])
if networks:
    networks[0]["Mode"] = "Shared"

with open(path, "wb") as f:
    plistlib.dump(cfg, f)
EOF

	open -a UTM
	wait_for_utm
else
	vm_backend=$(osascript - "$VM_NAME" <<'EOF' || true
on run argv
	tell application "UTM" to return (backend of virtual machine named (item 1 of argv)) as text
end run
EOF
	)
	if [[ "$vm_backend" != "qemu" ]]; then
		echo "setup-dev-vm: existing VM '$VM_NAME' uses backend '$vm_backend', not 'qemu' (required for VirGL 3D / Niri)." >&2
		echo "Delete '$VM_NAME' in UTM first, then re-run ./scripts/setup-dev-vm.sh." >&2
		exit 1
	fi
	echo "UTM VM '$VM_NAME' already exists at: $vm_bundle"
fi

# Ensure the NixOS installer ISO is mounted on the removable drive before booting (UTM keeps
# external removable ISO mounts in its registry rather than config.plist).
iso_mounted=$(osascript - "$VM_NAME" <<'EOF' || true
on run argv
	set vmName to item 1 of argv
	tell application "UTM"
		set vm to virtual machine named vmName
		set cfg to configuration of vm
		repeat with d in (drives of cfg)
			if removable of d is true then
				try
					set s to source of d
					if s is not missing value then return "yes"
				end try
			end if
		end repeat
		return "no"
	end tell
end run
EOF
)

if [[ "$iso_mounted" != "yes" ]]; then
	if [[ "$("$utmctl" status "$VM_NAME")" == "started" ]]; then
		echo "Stopping '$VM_NAME' to attach the NixOS installer ISO..."
		"$utmctl" stop "$VM_NAME" --force >/dev/null 2>&1 || true
		sleep 1
	fi
	echo "Attaching ISO to '$VM_NAME'..."
	osascript - "$VM_NAME" "$iso_path" <<'EOF'
on run argv
	set vmName to item 1 of argv
	set isoFile to POSIX file (item 2 of argv)
	tell application "UTM"
		set vm to virtual machine named vmName
		set cfg to configuration of vm
		set newDrives to {}
		repeat with d in (drives of cfg)
			if removable of d is true then
				set end of newDrives to {id:(id of d), source:isoFile}
			else
				set end of newDrives to {id:(id of d)}
			end if
		end repeat
		update configuration vm with {drives:newDrives}
	end tell
end run
EOF
fi

if [[ "$("$utmctl" status "$VM_NAME")" != "started" ]]; then
	echo "Starting '$VM_NAME'..."
	"$utmctl" start "$VM_NAME"
fi

if [[ "$SKIP_INSTALL" == "1" ]]; then
	echo "SKIP_INSTALL=1 set; VM is booting from the ISO."
	exit 0
fi

# Wait for UTM's ptty serial console so we can disable PTY ECHO immediately (before GRUB
# prints to ttyAMA0) and configure SSH + read the VM's IP without any manual input in UTM.
pty_dev=""
for _ in $(seq 1 150); do
	pty_dev=$(osascript - "$VM_NAME" <<'EOF' || true
on run argv
	set vmName to item 1 of argv
	tell application "UTM"
		set ports to serial ports of virtual machine named vmName
		if (count of ports) > 0 then
			return address of item 1 of ports
		end if
	end tell
end run
EOF
	)
	if [[ -n "$pty_dev" && -r "$pty_dev" && -w "$pty_dev" ]]; then
		break
	fi
	sleep 0.1
done

if [[ -z "$pty_dev" ]]; then
	echo "setup-dev-vm: no installer ptty serial port on '$VM_NAME' (if it is already installed, start it in UTM directly; delete the VM in UTM to reinstall)" >&2
	exit 1
fi

tmpdir=$(mktemp -d)
drain_pid=""
cleanup() {
	if [[ -n "$drain_pid" ]]; then
		kill "$drain_pid" 2>/dev/null || true
	fi
	rm -rf "$tmpdir"
}
trap cleanup EXIT

install_key="$tmpdir/install_key"
ssh-keygen -t ed25519 -N "" -f "$install_key" -q
install_pub=$(cat "$install_key.pub")

echo "Waiting for NixOS installer on $pty_dev and configuring temporary SSH access..."
vm_ip=$(python3 - "$pty_dev" "$install_pub" <<'EOF'
import os, re, select, sys, time, tty

pty_path, pubkey = sys.argv[1], sys.argv[2]
fd = os.open(pty_path, os.O_RDWR | os.O_NONBLOCK)
# Disable host PTY ECHO/ICANON immediately so UEFI/GRUB output is never echoed back as input.
tty.setraw(fd)
ansi_re = re.compile(r"\x1b(?:\[[0-9;?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\))")

def strip_ansi(s):
    return ansi_re.sub("", s)

def drain(buf, duration):
    end = time.time() + duration
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                chunk = os.read(fd, 8192)
                if chunk:
                    buf += chunk
            except BlockingIOError:
                pass
    return buf

def write_paced(data):
    for i in range(0, len(data), 32):
        os.write(fd, data[i:i + 32])
        time.sleep(0.02)

# Wait for the auto-logged-in nixos shell prompt while continuously draining the serial port.
# Never write to the serial port while UEFI/GRUB is still running, or GRUB can eat the input.
buf = b""
start = time.time()
deadline = start + 180
ready = False
linux_seen = False
while time.time() < deadline:
    buf = drain(buf, 1.0)
    clean = strip_ansi(buf[-4096:].decode("utf-8", errors="ignore"))
    if re.search(r"\[(?:nixos|root)@nixos:[^\]]*\][\$#]", clean):
        ready = True
        break
    if re.search(r"(Welcome to NixOS|nixos login:|automatic login)", clean):
        linux_seen = True
    # Only nudge with Enter once Linux is up (or after 15s of silence on an already-booted VM),
    # never while GRUB is active.
    if linux_seen or (time.time() - start > 15 and not re.search(r"GNU GRUB|Emacs-like", clean)):
        try:
            os.write(fd, b"\r")
        except OSError:
            pass

if not ready:
    sys.stderr.write("setup-dev-vm: timed out waiting for NixOS installer prompt on serial console\n")
    sys.exit(1)

cmd = (
    "sudo mkdir -p /root/.ssh && sudo chmod 700 /root/.ssh && "
    f"printf '%s\\n' '{pubkey}' | sudo tee /root/.ssh/authorized_keys >/dev/null && "
    "sudo chmod 600 /root/.ssh/authorized_keys && "
    "for _ in $(seq 1 30); do "
    "ip=$(ip -4 -o addr show scope global | awk '{split($4,a,\"/\"); print a[1]; exit}'); "
    "if [ -n \"$ip\" ]; then echo \"SETUP_VM_IP=$ip\"; break; fi; sleep 1; done\r"
)
write_paced(cmd.encode("utf-8"))

buf = b""
ip_deadline = time.time() + 45
vm_ip = ""
while time.time() < ip_deadline:
    buf = drain(buf, 0.5)
    text = strip_ansi(buf.decode("utf-8", errors="ignore"))
    matches = re.findall(r"SETUP_VM_IP=([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)", text)
    if matches:
        vm_ip = matches[-1]
        break

os.close(fd)
if not vm_ip:
    sys.stderr.write("setup-dev-vm: couldn't detect VM IPv4 address from installer\n")
    sys.exit(1)

print(vm_ip)
EOF
)

echo "Detected VM IP: $vm_ip"

# Keep draining the ptty in raw mode while nixos-anywhere runs so kernel/kexec output never
# echoes back or stalls the guest console.
python3 - "$pty_dev" <<'EOF' >/dev/null 2>&1 &
import os, select, sys, tty
fd = os.open(sys.argv[1], os.O_RDWR | os.O_NONBLOCK)
tty.setraw(fd)
while True:
    r, _, _ = select.select([fd], [], [], 1.0)
    if r:
        try:
            if not os.read(fd, 8192):
                break
        except OSError:
            break
EOF
drain_pid=$!

extra="$tmpdir/extra"
mkdir -p "$extra"
if [[ -r /etc/opnix-token ]]; then
	install -d -m 0755 "$extra/etc"
	install -m 0600 /etc/opnix-token "$extra/etc/opnix-token"
else
	echo "Warning: /etc/opnix-token not readable on this Mac; install will continue without it (run 'rebuild' inside the VM later)." >&2
fi

# Pass gh's GitHub token so nixos-anywhere can evaluate private inputs (yonder).
if command -v gh >/dev/null 2>&1 && token=$(gh auth token 2>/dev/null) && [[ -n "$token" ]]; then
	export NIX_CONFIG="access-tokens = github.com=$token"
fi

echo "Installing .#dev-vm to root@$vm_ip via nixos-anywhere..."
nix run github:nix-community/nixos-anywhere -- \
	--flake "$repo_root#dev-vm" \
	--target-host "root@$vm_ip" \
	-i "$install_key" \
	--ssh-option IdentityAgent=none \
	--extra-files "$extra" \
	--build-on remote \
	--generate-hardware-config nixos-generate-config "$repo_root/hosts/dev-vm/hardware-configuration.nix"

kill "$drain_pid" 2>/dev/null || true
drain_pid=""

echo "Stopping '$VM_NAME' to eject the installer ISO and remove the installer serial port..."
"$utmctl" stop "$VM_NAME" --force >/dev/null 2>&1 || true
sleep 2
quit_utm

plist="$vm_bundle/config.plist"
python3 - "$plist" <<'EOF'
import plistlib, sys

path = sys.argv[1]
with open(path, "rb") as f:
    cfg = plistlib.load(f)

cfg["Drive"] = [
    d for d in cfg.get("Drive", [])
    if not d.get("ReadOnly", False) and d.get("ImageType") != "CD"
]
# Remove the ptty serial port after install so an unattached serial port never stalls boot.
cfg["Serial"] = []

with open(path, "wb") as f:
    plistlib.dump(cfg, f)
EOF

open -a UTM
wait_for_utm
echo "Booting '$VM_NAME' into Niri..."
"$utmctl" start "$VM_NAME"
echo "Done! Put the UTM window in a fullscreen macOS Space and finish first-login steps in docs/new-dev-vm.md."
