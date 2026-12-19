#!/usr/bin/env bash
# Build a full postmarketOS image for the OPPO A37 (oppo-a37f) with:
#   - UI "buffyboard" for getty/login, plus autostart Sway+foot terminal
#     fullscreen (wvkbd keyboard, volume-key font size, Recent-button
#     keyboard toggle) after login - Termux-like terminal, no SXMO desktop
#   - TM NT35521S panel support (panel-oppo-a37-tm-nt35521s.c)
#   - user "user", password 147147 (same first password as upstream)
#
# Assumes pmbootstrap is already installed and initialized (see
# .github/workflows/build-pmos-image.yml, which follows the same
# pattern as the Cheip OS "Port images" workflow).
#
# Adaptation of the build sequence in shitodcy's README
# (pmbootstrap init -> copy device+kernel aports -> checksum ->
# config device -> install --split -> export), with the init
# questions replaced by `pmbootstrap config ...` after a
# `yes "" | pmbootstrap init` with defaults.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${OUT:-$ROOT/out}"
PORT_CLONE="$ROOT/work/pmos-port"
EXP="$ROOT/work/export"
PMOS_PASSWORD="${PMOS_PASSWORD:-147147}"
# Keep the same Termux-like CLI set as the initial console build.
EXTRA_PACKAGES="openssh,tmux,vim,nano,less,curl,wget,git,htop,usbutils,util-linux,shadow,iptables,sway,foot,wvkbd-mobintl,seatd,seatd-openrc,tinydm,swaybg,wtype,font-dejavu,grim,dnscrypt-proxy,stubby,libcap"

fail_tail() {
	local log
	log="$(pmbootstrap config work)/log.txt"
	echo "error: $1 failed" >&2
	echo "=== error lines from pmbootstrap log ===" >&2
	grep -n "error:\|Error:\|FAILED\|undefined reference\|No rule to make\|fatal:" "$log" | tail -120 >&2 || true
	echo "=== last lines of pmbootstrap log ===" >&2
	tail -n 250 "$log" >&2 || true
	exit 1
}

APORTS="$(pmbootstrap config aports)"
echo "APORTS=$APORTS"

# --- Fetch the shitodcy porting repo (device/kernel aports + twrp_installer) ---
if [ ! -d "$PORT_CLONE/linux-postmarketos-qcom-msm8916" ]; then
	rm -rf "$PORT_CLONE"
	git clone --depth 1 \
		https://github.com/shitodcy/postmarketos-oppo-a37f-mainline-kernel.git \
		"$PORT_CLONE"
fi

# --- Install device + kernel aports into pmaports (device/testing) ---
rm -rf "$APORTS/device/testing/device-oppo-a37f" \
       "$APORTS/device/testing/linux-postmarketos-qcom-msm8916" \
       "$APORTS/device/testing/firmware-oppo-a37f"
cp -r "$PORT_CLONE/device-oppo-a37f" "$APORTS/device/testing/"
cp -r "$PORT_CLONE/linux-postmarketos-qcom-msm8916" "$APORTS/device/testing/"
# device-oppo-a37f depends on firmware-oppo-a37f (WiFi blobs) - without
# it pmbootstrap fails with "dependency not found: firmware-oppo-a37f"
cp -r "$PORT_CLONE/firmware-oppo-a37f" "$APORTS/device/testing/"

# Userspace pd-mapper was removed from pmaports (2026-09) in favour
# of the in-kernel implementation. The kernel config already has
# CONFIG_QCOM_PD_MAPPER=m, so just drop the stale dependency from
# the device package (per the pmOS blog "Userspace pd-mapper removed").
sed -i '/^\tpd-mapper$/d' "$APORTS/device/testing/device-oppo-a37f/APKBUILD"
if grep -qE '^[[:space:]]*pd-mapper[[:space:]]*$' "$APORTS/device/testing/device-oppo-a37f/APKBUILD"; then
	echo "error: pd-mapper still present in device-oppo-a37f depends" >&2
	exit 1
fi

# --- Inject the TM NT35521S panel into the kernel aport ---
# Mirrors how the APKBUILD injects the BOE panel driver:
# copy the .c file via source=, cp it into msm8916-generated/ in
# prepare(), append obj-y, and switch the panel compatible in the DTS.
KERNEL_APORT="$APORTS/device/testing/linux-postmarketos-qcom-msm8916"
cp "$ROOT/panel-oppo-a37-tm-nt35521s.c" "$KERNEL_APORT/"
cp "$ROOT/0006-wcn36xx-event312.patch" "$KERNEL_APORT/"
python3 - "$KERNEL_APORT/APKBUILD" "$KERNEL_APORT/panel-oppo-a37-tm-nt35521s.c" "$KERNEL_APORT/0006-wcn36xx-event312.patch" <<'PY'
import hashlib, sys

apkbuild_path, driver_path, patch_path = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(apkbuild_path).read()
driver_name = "panel-oppo-a37-tm-nt35521s.c"
patch_name = "0006-wcn36xx-event312.patch"

def sub_once(old, new, what):
    global text
    assert text.count(old) == 1, f"expected exactly 1 occurrence for {what}, got {text.count(old)}"
    text = text.replace(old, new)

# 1. add the driver file to source=
sub_once("\tpanel-oppo-a37-boe-ili9881c.c\n",
         "\tpanel-oppo-a37-boe-ili9881c.c\n\t" + driver_name + "\n\t" + patch_name + "\n",
         "source= entry")


# 2. add its sha512 to sha512sums=
digest = hashlib.sha512(open(driver_path, "rb").read()).hexdigest()
sub_once('sha512sums="\n',
         'sha512sums="\n' + digest + "  " + driver_name + "\n",
         "sha512sums entry")

# 3. prepare(): copy/generate our driver like the BOE one, and
#    switch the panel compatible in the DTS after patches are applied
boe_cp = '\tcp "$srcdir/panel-oppo-a37-boe-ili9881c.c" drivers/gpu/drm/panel/msm8916-generated/\n'
sub_once(boe_cp,
         boe_cp
         + '\tcp "$srcdir/' + driver_name + '" drivers/gpu/drm/panel/msm8916-generated/\n'
         + "\tsed -i 's/oppo,a37-boe-ili9881c/oppo,a37-tm-nt35521s/' arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts\n"
         + "\tprintf '%s\\n' '' '&wcnss_wifi {' '  local-mac-address = [a8 1b 5a 84 82 03];' '};' >> arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts\n"
         + "\tsed -i 's/WCN36XX_CFG_VAL(PS_DATA_INACTIVITY_TIMEOUT, 200)/WCN36XX_CFG_VAL(PS_DATA_INACTIVITY_TIMEOUT, 3600000)/g' drivers/net/wireless/ath/wcn36xx/smd.c\n"
         + "\tsed -i 's/WCN36XX_CFG_VAL(ENABLE_DYNAMIC_WMMPS, 1)/WCN36XX_CFG_VAL(ENABLE_DYNAMIC_WMMPS, 0)/g' drivers/net/wireless/ath/wcn36xx/smd.c\n"
         + "\tsed -i 's/wcn36xx_smd_enter_imps(wcn);/\\/\\* enter_imps disabled (local fix) \\*\\/;/' drivers/net/wireless/ath/wcn36xx/main.c\n"
         + "\tgrep -q 'WCN36XX_CFG_VAL(PS_DATA_INACTIVITY_TIMEOUT, 3600000)' drivers/net/wireless/ath/wcn36xx/smd.c\n"
         + "\tgrep -q 'local-mac-address' arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts\n"
         + "\tprintf '%s\\n' '' '&tlmm {' '    usb_id_default: usb-id-default-state {' '        pins = \"gpio110\";' '        function = \"gpio\";' '        drive-strength = <8>;' '        bias-pull-up;' '    };' '};' '' '&usb {' '    dr_mode = \"otg\";' '    extcon = <&bq24196>, <&usb_id>;' '    vbus-supply = <&usb_otg_vbus>;' '};' '' '&usb_hs_phy {' '    extcon = <&bq24196>;' '};' '' '/ {' '    usb_id: usb-id {' '        compatible = \"linux,extcon-usb-gpio\";' '        id-gpios = <&tlmm 110 GPIO_ACTIVE_HIGH>;' '        pinctrl-names = \"default\";' '        pinctrl-0 = <&usb_id_default>;' '    };' '};' >> arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts\n"
         + "\tsed -i 's/^# CONFIG_EXTCON_USB_GPIO is not set/CONFIG_EXTCON_USB_GPIO=y/; s/^CONFIG_EXTCON_USB_GPIO=m/CONFIG_EXTCON_USB_GPIO=y/' .config\n"
         + "\tgrep -q '^CONFIG_EXTCON_USB_GPIO=y' .config || echo 'CONFIG_EXTCON_USB_GPIO=y' >> .config\n"
         + "\tgrep -q 'extcon = <&bq24196>, <&usb_id>' arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts\n"
         + "\tgrep -q 'CONFIG_EXTCON_USB_GPIO=y' .config\n",
         "prepare() cp line")

boe_obj = '\techo "obj-y += panel-oppo-a37-boe-ili9881c.o" >> drivers/gpu/drm/panel/msm8916-generated/Makefile\n'
sub_once(boe_obj,
         boe_obj + '\techo "obj-y += panel-oppo-a37-tm-nt35521s.o" >> drivers/gpu/drm/panel/msm8916-generated/Makefile\n',
         "prepare() obj-y line")

open(apkbuild_path, "w").write(text)
print("APKBUILD patched for TM NT35521S panel")
PY

# --- Pre-seed the kernel tarball into pmbootstrap's distfiles cache ---
# abuild's fetch (inside the native chroot) downloads the kernel
# tarball from codeload.github.com, which intermittently rate-limits
# GitHub-hosted runners (HTTP 429). Downloading it here first, with
# retries and a git-archive fallback, avoids that. On the fallback
# path the tarball bytes differ from GitHub's archive, but the
# `pmbootstrap checksum` below regenerates the APKBUILD sha512sums
# from the seeded file, so the build stays consistent.
KERNEL_TARBALL="linux-postmarketos-qcom-msm8916-v6.12.1-msm8916.tar.gz"
KERNEL_SHA512="e46fecfdab77f26c5127ddfd057d31bdf441da7fbf233cd574b396e762ea8992af65f577c595bab6761d1d339016733eb3ab652bf3a221e8b1f6bad4aa6adef5"
DISTFILES="$(pmbootstrap config work)/cache/distfiles"
mkdir -p "$DISTFILES" "$ROOT/work"
if [ ! -f "$DISTFILES/$KERNEL_TARBALL" ]; then
	if curl -L --fail --retry 5 --retry-all-errors --retry-delay 10 \
		-o "$DISTFILES/$KERNEL_TARBALL.tmp" \
		"https://codeload.github.com/msm8916-mainline/linux/tar.gz/refs/tags/v6.12.1-msm8916" \
		&& printf '%s  %s\n' "$KERNEL_SHA512" "$DISTFILES/$KERNEL_TARBALL.tmp" | sha512sum -c -; then
		mv "$DISTFILES/$KERNEL_TARBALL.tmp" "$DISTFILES/$KERNEL_TARBALL"
	else
		echo "warning: kernel tarball download failed/unverified, seeding distfiles via git archive fallback" >&2
		rm -f "$DISTFILES/$KERNEL_TARBALL.tmp"
		rm -rf "$ROOT/work/kernel-src"
		git clone --depth 1 --branch v6.12.1-msm8916 \
			https://github.com/msm8916-mainline/linux.git "$ROOT/work/kernel-src"
		git -C "$ROOT/work/kernel-src" archive --format=tar.gz \
			--prefix=linux-6.12.1-msm8916/ \
			-o "$DISTFILES/$KERNEL_TARBALL" HEAD
	fi
fi
ls -lh "$DISTFILES/$KERNEL_TARBALL"

# Also copy the seeded tarball into the chroots' distfiles dirs: depending
# on the pmbootstrap version the host cache may not be bind-mounted into
# the chroot, and abuild then re-fetches from codeload (429-prone).
seed_chroot_distfiles() {
	local work
	work="$(pmbootstrap config work)"
	for chroot in chroot_native chroot_buildroot; do
		if [ -d "$work/$chroot" ]; then
			sudo mkdir -p "$work/$chroot/var/cache/distfiles"
			sudo cp -f "$DISTFILES/$KERNEL_TARBALL" "$work/$chroot/var/cache/distfiles/$KERNEL_TARBALL" || true
		fi
	done
}
seed_chroot_distfiles || true

# Regenerate the kernel aport's sha512sums from the local files ourselves.
# `pmbootstrap checksum` is unreliable here (it fails copying APKBUILD back
# from the native chroot), and abuild verifies checksums before building.
# Hashing the actual aport files + the seeded tarball avoids stale sums.
python3 - "$KERNEL_APORT/APKBUILD" "$KERNEL_APORT" "$DISTFILES/$KERNEL_TARBALL" <<'PY'
import hashlib, os, re, sys

apkbuild, aport, tarball = sys.argv[1:4]
text = open(apkbuild).read()
names = [
	# Keep this in the same order as source= in APKBUILD; abuild pairs
	# checksum lines with source entries positionally.
	"panel-oppo-a37-boe-ili9881c.c",
	"panel-oppo-a37-tm-nt35521s.c",
	"0006-wcn36xx-event312.patch",
	"linux-postmarketos-qcom-msm8916-v6.12.1-msm8916.tar.gz",
	"config-postmarketos-qcom-msm8916.aarch64",
	"config-postmarketos-qcom-msm8916.armv7",
	"0001-kbuild-Add-fno-builtin-wcslen.patch",
	"0002-oppo-a37-panel-driver.patch",
	"0003-wcn36xx-disable-hwcrypto-bmps.patch",
]
lines = []
for name in names:
	path = tarball if name.endswith(".tar.gz") else os.path.join(aport, name)
	digest = hashlib.sha512(open(path, "rb").read()).hexdigest()
	lines.append(f"{digest}  {name}")
new_block = 'sha512sums="\n' + "\n".join(lines) + '"\n'
text, n = re.subn(r'(?ms)^sha512sums=".*?"\n', new_block, text, count=1)
assert n == 1, "sha512sums block not found in kernel APKBUILD"
open(apkbuild, "w").write(text)
print("Regenerated kernel aport sha512sums")
PY

# --- Configure the build: device + console UI (buffyboard keyboard) ---
pmbootstrap config device oppo-a37f || fail_tail "pmbootstrap config device"
# buffyboard = plain framebuffer TTY console with touchscreen keyboard
# (postmarketos-ui-buffyboard); no SXMO/Wayland graphical UI.
pmbootstrap config ui buffyboard || fail_tail "pmbootstrap config ui"
pmbootstrap config hostname oppo-a37f || fail_tail "pmbootstrap config hostname"
pmbootstrap config timezone Asia/Jakarta || fail_tail "pmbootstrap config timezone"
# The device package ships OpenRC services (usb-network-fix.initd and a
# plymouth-openrc-plugin dependency); pmbootstrap now defaults to
# systemd, so explicitly match the maintainer's tested OpenRC setup.
pmbootstrap config service_manager openrc || fail_tail "pmbootstrap config service_manager"

# Nura pmbootstrap 3.13.0 can fail while copying APKBUILD back from the
# native chroot even though the injected driver sha512 and the pre-seeded
# kernel tarball are valid. Treat it as best-effort; real source errors are
# caught by the kernel build / install steps below.
pmbootstrap checksum device-oppo-a37f linux-postmarketos-qcom-msm8916 \
	|| echo "warning: pmbootstrap checksum failed (using existing sha512sums)" >&2

seed_chroot_distfiles || true

# Build the kernel explicitly first (the long pole), with one retry
# in case a mirror hiccups - same pattern as the Cheip OS workflow.
pmbootstrap build --arch aarch64 linux-postmarketos-qcom-msm8916 \
	|| { sleep 60; pmbootstrap build --arch aarch64 linux-postmarketos-qcom-msm8916; } \
	|| fail_tail "pmbootstrap build kernel"

# --- Install the TTY-only rootfs (--split: separate boot/root images,
#     as required by the lk2nd + ext2 boot partition layout) ---
pmbootstrap -y install --zap --split --password "$PMOS_PASSWORD" \
	--add "$EXTRA_PACKAGES" \
	|| { sleep 60; pmbootstrap -y install --zap --split --password "$PMOS_PASSWORD" --add "$EXTRA_PACKAGES"; } \
	|| fail_tail "pmbootstrap install"

rm -rf "$EXP"
pmbootstrap export "$EXP" || fail_tail "pmbootstrap export"
ls -lh "$EXP"

# --- Console overlay: large TTY font + keyboard maps ---
# Mount the freshly exported rootfs and drop in consolefont/keymaps config
# (hardware keyboard on the TTY; buffyboard provides the on-screen one).
# This is best-effort: if loop mounting is unavailable we keep going.
FONT_OVERLAY="$ROOT/work/font-overlay"
rm -rf "$FONT_OVERLAY"
mkdir -p "$FONT_OVERLAY/etc/conf.d" \
         "$FONT_OVERLAY/home/user/.config/sway" \
         "$FONT_OVERLAY/home/user/.config/foot" \
         "$FONT_OVERLAY/home/user/.config/neofetch"
cat > "$FONT_OVERLAY/etc/conf.d/consolefont" << 'EOF'
consolefont="/usr/share/consolefonts/ter-v32b.psf.gz"
EOF
cat > "$FONT_OVERLAY/etc/conf.d/keymaps" << 'EOF'
keymap="us"
windowkeys="YES"
extended_keymaps=""
EOF
cat > "$FONT_OVERLAY/home/user/.config/sway/config" << 'EOF'
output * bg #000000 solid_color
input * xkb_layout us
input "0:0:buffyboard" events disabled
font pango:DejaVu Sans Mono 10
exec wvkbd-mobintl
exec foot
for_window [app_id="foot"] fullscreen enable
bindsym XF86AudioLowerVolume exec ~/vol-font.sh down
bindsym XF86AudioRaiseVolume exec ~/vol-font.sh up
bindsym XF86PowerOff exec ~/screen-toggle.sh
exec python3 /home/user/front-buttons.py
EOF
cat > "$FONT_OVERLAY/home/user/.config/foot/foot.ini" << 'EOF'
[main]
font=DejaVu Sans Mono:size=7
shell=/home/user/foot-shell.sh
[mouse]
hide-when-typing=yes
EOF
cat > "$FONT_OVERLAY/home/user/foot-shell.sh" << 'EOF'
#!/bin/sh
command -v neofetch >/dev/null 2>&1 && neofetch
exec /bin/sh -l
EOF
cat > "$FONT_OVERLAY/home/user/.config/neofetch/fetch-ssh.py" << 'EOF'
#!/usr/bin/env python3
import os, re, shutil, subprocess, sys

home = os.path.expanduser("~")
art_path = os.path.join(home, ".config/neofetch/nura.txt")
try:
    rows = [r.replace("${c1}", "").rstrip() for r in open(art_path).read().splitlines()]
except Exception:
    sys.exit(0)
try:
    out = subprocess.run(["neofetch", "--stdout"], capture_output=True, text=True, timeout=20).stdout
except Exception:
    sys.exit(0)
specs = [ln.rstrip() for ln in out.splitlines() if ln.strip() != ""]
# --stdout omits WM/Terminal without a GUI session env; add them to match foot.
if not any(s.startswith("WM:") for s in specs):
    specs.append("WM: sway")
if not any(s.startswith("Terminal:") for s in specs):
    specs.append("Terminal: ssh")
_order = ["OS:", "Host:", "Kernel:", "Uptime:", "Packages:", "Shell:", "Resolution:", "WM:", "Terminal:", "CPU:", "Memory:"]
specs = [specs[0], specs[1]] + [next((s for s in specs if s.startswith(k)), None) for k in _order]
specs = [s for s in specs if s]
GREEN = "\033[1;38;2;0;132;67m"
RESET = "\033[0m"
width = shutil.get_terminal_size((80, 24)).columns
art_w = max((len(r) for r in rows), default=0)
avail = width - art_w - 2

def fmt_spec(ln):
    if ": " in ln:
        k, v = ln.split(": ", 1)
        return f"\033[1m{k}:{RESET} {v}"
    return ln

def short_spec(ln):
    ln = ln.replace(" aarch64", "")
    ln = re.sub(r"^Uptime: (\d+) hours?, (\d+) mins$", r"Uptime: \1h\2m", ln)
    ln = re.sub(r"^Uptime: (\d+) mins$", r"Uptime: \1m", ln)
    ln = re.sub(r"^Packages: (\d+) \(apk\)$", r"Packages: \1", ln)
    ln = re.sub(r"^Kernel: (\S+)-.*$", r"Kernel: \1", ln)
    ln = re.sub(r"^Memory: (\d+)MiB / (\d+)MiB$", r"Memory: \1/\2MiB", ln)
    ln = re.sub(r"^Terminal: .*", "Terminal: ssh", ln)
    return ln

if avail >= 15:
    full = avail >= 24
    for i in range(max(len(rows), len(specs))):
        left = rows[i] if i < len(rows) else ""
        right = specs[i] if i < len(specs) else ""
        if not full and right:
            right = short_spec(right)[:avail]
        if left:
            sys.stdout.write(f"{GREEN}{left.ljust(art_w)}{RESET}  {fmt_spec(right)}\n" if right else f"{GREEN}{left}{RESET}\n")
        elif right:
            sys.stdout.write(f"{' ' * art_w}   {fmt_spec(right)}\n")
else:
    sys.stdout.write(GREEN + "\n".join(rows) + "\n" + RESET)
    for ln in specs:
        sys.stdout.write(fmt_spec(ln) + "\n")
EOF
cat > "$FONT_OVERLAY/home/user/vol-font.sh" << 'EOF'
#!/bin/sh
[ -z "$XDG_RUNTIME_DIR" ] && export XDG_RUNTIME_DIR=/tmp/xdg-$(id -u)
[ -z "$WAYLAND_DISPLAY" ] && export WAYLAND_DISPLAY=wayland-1
case "$1" in
  up)   wtype -s 50 -M ctrl -P plus -p plus -m ctrl ;;
  down) wtype -s 50 -M ctrl -P minus -p minus -m ctrl ;;
esac
EOF
cat > "$FONT_OVERLAY/home/user/screen-toggle.sh" << 'EOF'
#!/bin/sh
[ -z "$XDG_RUNTIME_DIR" ] && export XDG_RUNTIME_DIR=/tmp/xdg-$(id -u)
SOCK=$(ls "$XDG_RUNTIME_DIR"/sway-ipc.*.sock 2>/dev/null | head -1)
[ -n "$SOCK" ] && export SWAYSOCK="$SOCK"
cur=$(swaymsg -t get_outputs 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); print(str(d[0].get("power", True)).lower())' 2>/dev/null)
if [ "$cur" = "true" ]; then
  swaymsg "output DSI-1 power off" >/dev/null 2>&1
else
  swaymsg "output DSI-1 power on" >/dev/null 2>&1
  sleep 1
  now=$(swaymsg -t get_outputs 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); print(str(d[0].get("power", True)).lower())' 2>/dev/null)
  if [ "$now" != "true" ]; then
    swaymsg "output DSI-1 power on" >/dev/null 2>&1
    sleep 1
    swaymsg reload >/dev/null 2>&1
  fi
fi
EOF
cat > "$FONT_OVERLAY/home/user/.ashrc" << 'EOF'
PS1='\[\033[01;32m\]\u@\h\[\033[01;34m\]:\w\[\033[01;33m\]\$\[\033[00m\] '
EOF
cat > "$FONT_OVERLAY/home/user/.profile" << 'EOF'
export ENV="$HOME/.ashrc"
EOF
cat > "$FONT_OVERLAY/home/user/front-buttons.py" << 'EOF'
#!/usr/bin/env python3
# Front bezel buttons daemon: the capacitive strip below the display
# reports plain MT touches at raw Y>=1780 (below active area) on the
# Synaptics event2 device - there are no KEY_HOME/BACK events in mainline.
# Classify by X thirds (raw width 1100): left=Recent, center=Home, right=Back.
import struct, subprocess, time, sys, os

DEV = "/dev/input/event2"
LOG = "/tmp/buttons.log"
YStart = 1780

def run(cmd):
    try:
        subprocess.run(cmd, shell=True, timeout=5,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass

def action(zone, x, y):
    ts = time.strftime("%H:%M:%S")
    with open(LOG, "a") as f:
        f.write(f"{ts} {zone} x={x} y={y}\n")
    if zone == "home":
        # focus foot if running, otherwise launch it
        r = subprocess.run(["pgrep", "-x", "foot"], capture_output=True)
        if r.returncode == 0:
            run("swaymsg '[app_id=\"foot\"] focus'")
        else:
            run("swaymsg exec foot")
    elif zone == "back":
        run("wtype -s 50 -k Escape")
    elif zone == "recent":
        run("killall -RTMIN wvkbd-mobintl")

# resolve touchscreen node by name so eventN changes across boots don't matter
devpath = DEV
try:
    txt = open("/proc/bus/input/devices").read()
    for block in txt.split("\n\n"):
        if 'Name="Synaptics s3203_ver5"' in block:
            m = re_search = None
            import re
            mm = re.search(r'Handlers=.*(event\d+)', block)
            if mm:
                devpath = "/dev/input/" + mm.group(1)
            break
except Exception:
    pass

f = open(devpath, "rb", buffering=0)
fmt = "llHHi"
sz = struct.calcsize(fmt)
slots = {}
cur = 0
last_act = 0.0
while True:
    data = f.read(sz)
    if len(data) < sz:
        break
    _, _, typ, code, val = struct.unpack(fmt, data)
    if typ != 3:  # EV_ABS only
        continue
    if code == 47:  # ABS_MT_SLOT
        cur = val
        slots.setdefault(cur, {})
    elif code == 57:  # ABS_MT_TRACKING_ID
        st = slots.setdefault(cur, {})
        if val == -1:
            x, y = st.get(53), st.get(54)
            if x is not None and y is not None and y >= YStart:
                now = time.time()
                if now - last_act > 0.8:
                    last_act = now
                    zone = "recent" if x < 367 else ("home" if x < 733 else "back")
                    action(zone, x, y)
            slots[cur] = {}
        else:
            slots[cur] = {"53": None}
    elif code in (53, 54):
        slots.setdefault(cur, {})[code] = val
EOF
# NOTE: last art line ends in backslash+space on purpose (stops neofetch
# from printing a literal reset-code artifact after it).
cat > "$FONT_OVERLAY/home/user/.config/neofetch/nura.txt" << 'EOF'
${c1}                 /\
${c1}                /  \
${c1}               /    \
${c1}              /      \
${c1}             /        \
${c1}            /          \
${c1}            \           \
${c1}          /\ \____       \
${c1}         /  \____ \       \
${c1}        /       /  \       \
${c1}       /       /    \    ___\
${c1}      /       /      \  / ____
${c1}     /       /        \/ /    \
${c1}    /       / __________/      \
${c1}   /        \ \                 \
${c1}  /          \ \                 \
${c1} /           / /                  \
${c1}/___________/ /____________________\ 
EOF
cat > "$FONT_OVERLAY/home/user/.config/neofetch/config.conf" << 'EOF'
image_backend="ascii"
image_source="/home/user/.config/neofetch/nura.txt"
ascii_distro="auto"
ascii_colors=(29 29 29 29 29 29 29)
EOF
chmod 0755 \
  "$FONT_OVERLAY/home/user/foot-shell.sh" \
  "$FONT_OVERLAY/home/user/vol-font.sh" \
  "$FONT_OVERLAY/home/user/screen-toggle.sh" \
  "$FONT_OVERLAY/home/user/.config/neofetch/fetch-ssh.py"
if sudo -n true 2>/dev/null; then
  ROOT_MNT="$ROOT/work/rootfs-mnt"
  rm -rf "$ROOT_MNT"; mkdir -p "$ROOT_MNT"
  if sudo mount -o loop,rw "$EXP/oppo-a37f-root.img" "$ROOT_MNT"; then
    sudo cp -a "$FONT_OVERLAY/." "$ROOT_MNT/"

    # The pmOS default user is NOT uid 1000 on current pmbootstrap images
    # (it is 10000). Read the real uid/gid from the image's own
    # /etc/passwd instead of guessing: if /home/user belongs to another
    # uid, the console/SSH session fails with
    # "mkdir: cannot create directory '/home/user/.local': Permission denied".
    USER_UID=$(awk -F: '$6=="/home/user"{print $3}' "$ROOT_MNT/etc/passwd" | head -n1)
    USER_GID=$(awk -F: '$6=="/home/user"{print $4}' "$ROOT_MNT/etc/passwd" | head -n1)
    [ -n "$USER_UID" ] || USER_UID=10000
    [ -n "$USER_GID" ] || USER_GID=10000
    echo "pmOS user uid:gid = $USER_UID:$USER_GID"

    # cp -a also copies the staging dirs' owner (runner UID 1001) onto
    # /home, /etc and /etc/conf.d. Restore root ownership there.
    sudo chown root:root "$ROOT_MNT/home" "$ROOT_MNT/etc" \
        "$ROOT_MNT/etc/conf.d" \
        "$ROOT_MNT/etc/conf.d/consolefont" \
        "$ROOT_MNT/etc/conf.d/keymaps" 2>/dev/null || true
    sudo chown -R "$USER_UID:$USER_GID" "$ROOT_MNT/home/user"
    sudo chmod 0755 "$ROOT_MNT/home/user"

    # Pre-create the XDG dirs as the real user so the first session does not
    # depend on mkdir succeeding inside /home/user.
    sudo install -d -o "$USER_UID" -g "$USER_GID" -m 0755 \
        "$ROOT_MNT/home/user/.cache" \
        "$ROOT_MNT/home/user/.local" \
        "$ROOT_MNT/home/user/.local/share" \
        "$ROOT_MNT/home/user/.local/state" \
        "$ROOT_MNT/home/user/.config"

    # No tinydm/SXMO session in the console UI (getty login instead).

    # Audio needs the audio group; user is already in input/video/netdev/plugdev.
    sudo python3 - "$ROOT_MNT/etc/group" user <<'PY'
import sys
path, user = sys.argv[1], sys.argv[2]
groups = ("audio", "input", "video", "netdev", "plugdev", "wheel", "seat")
lines = open(path).read().splitlines()
changed = False
for i, line in enumerate(lines):
    parts = line.split(":")
    if len(parts) < 4 or parts[0] not in groups:
        continue
    members = [m for m in parts[3].split(",") if m]
    if user not in members:
        members.append(user)
        parts[3] = ",".join(members)
        lines[i] = ":".join(parts)
        changed = True
open(path, "w").write("\n".join(lines) + "\n")
print("group membership patched" if changed else "group membership already ok")
PY

    # Console font: the consolefont service is not enabled by default in
    # the exported rootfs, and BusyBox setfont does not search the font
    # directory (the conf above uses a full path). Enable it in boot.
    sudo ln -sf /etc/init.d/consolefont \
      "$ROOT_MNT/etc/runlevels/boot/consolefont"

    # Buffyboard scans input devices only once at startup; on this device
    # the Synaptics i2c touchscreen can probe after the service starts,
    # leaving the on-screen keyboard dead until manually restarted.
    # Wait for the touchscreen in start_pre() before buffyboard scans.
    if [ -f "$ROOT_MNT/etc/init.d/buffyboard" ]; then
      sudo python3 - "$ROOT_MNT/etc/init.d/buffyboard" <<'PY'
import sys
path = sys.argv[1]
text = open(path).read()
if "Synaptics s3203" not in text:
    wait = (
        "\t# Wait for the Synaptics touchscreen: buffyboard scans input\n"
        "\t# devices only once at startup and i2c probe can land later.\n"
        "\t_n=0\n"
        "\twhile ! grep -q \"Synaptics s3203\" /proc/bus/input/devices 2>/dev/null; do\n"
        "\t\t[ \"$_n\" -ge 150 ] && break\n"
        "\t\tsleep 0.2\n"
        "\t\t_n=$((_n+1))\n"
        "\tdone\n"
    )
    assert "start_pre()\n{\n" in text
    text = text.replace("start_pre()\n{\n", "start_pre()\n{\n" + wait, 1)
    open(path, "w").write(text)
    print("buffyboard touchscreen wait patched")
PY
    fi

    # Grow the root filesystem to partition size on first boot (the
    # exported rootfs image is only ~1.1G while userdata is ~11G). The
    # TWRP installer also tries resize2fs right after writing the image;
    # this online resize is the fallback and a no-op once full-sized.
    sudo tee "$ROOT_MNT/etc/init.d/resize-root" >/dev/null << 'RSZ'
#!/sbin/openrc-run
description="Grow root filesystem to partition size (online resize after flash)"
depend() {
	after modules
	before localmount
}
start() {
	local dev=/dev/mmcblk0p38
	[ -b "$dev" ] || dev=/dev/disk/by-label/pmOS_root
	[ -b "$dev" ] || return 0
	ebegin "Resizing root filesystem to partition size"
	resize2fs "$dev" >>/var/log/resize-root.log 2>&1
	eend $?
}
RSZ
    sudo chmod 0755 "$ROOT_MNT/etc/init.d/resize-root"
    sudo ln -sf /etc/init.d/resize-root \
      "$ROOT_MNT/etc/runlevels/boot/resize-root"

    # Home ownership/dirs are fixed above at build time; no per-boot
    # SXMO/tinydm repair service in the console UI.

    # Graphical terminal autostart: seatd + tinydm (autologin sway session
    # with the user config above: fullscreen foot + wvkbd).
    # Buffyboard stays enabled for the getty login that precedes it; sway
    # ignores its uinput keyboard via the input config above.
    sudo install -d -m 0755 "$ROOT_MNT/etc/tinydm.d/env-wayland.d" \
      "$ROOT_MNT/var/lib/tinydm"
    sudo tee "$ROOT_MNT/etc/tinydm.d/env-wayland.d/10-xdg-runtime.sh" >/dev/null << 'XDGSH'
export XDG_RUNTIME_DIR=/tmp/xdg-$(id -u)
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
XDGSH
    sudo chmod 0644 "$ROOT_MNT/etc/tinydm.d/env-wayland.d/10-xdg-runtime.sh"
    sudo ln -sf /usr/share/wayland-sessions/sway.desktop \
      "$ROOT_MNT/var/lib/tinydm/default-session.desktop"
    if [ -f "$ROOT_MNT/etc/init.d/seatd" ]; then
      sudo ln -sf /etc/init.d/seatd \
        "$ROOT_MNT/etc/runlevels/default/seatd"
    fi
    if [ -f "$ROOT_MNT/etc/init.d/tinydm" ]; then
      sudo ln -sf /etc/init.d/tinydm \
        "$ROOT_MNT/etc/runlevels/default/tinydm"
    fi

    # Fetch on login shells: VT console (TERM=linux, stacked) and SSH
    # sessions (side-by-side via fetch-ssh.py); after auth only.
    sudo tee "$ROOT_MNT/etc/profile.d/99-nura-fetch.sh" >/dev/null << 'FETCHSH'
# Nura fetch on login shells:
# - VT console (TERM=linux): stacked banner + specs (narrow console)
# - SSH sessions (SSH_CONNECTION set): side-by-side like foot, width-adaptive
# Runs only after successful login (sourced by the login shell); the
# sshd password prompt before authentication is unaffected.
# Foot sessions (TERM=foot*) are unaffected - foot-shell.sh handles those.
if [ "${TERM:-}" = "linux" ]; then
  _nura_art="$HOME/.config/neofetch/nura.txt"
  if [ -f "$_nura_art" ]; then
    printf '\033[38;2;0;132;67m'
    sed 's/\${c1}//g' "$_nura_art"
    printf '\033[0m'
  fi
  command -v neofetch >/dev/null 2>&1 && neofetch --stdout
  unset _nura_art
elif [ -n "${SSH_CONNECTION:-}" ]; then
  [ -f "$HOME/.config/neofetch/fetch-ssh.py" ] && python3 "$HOME/.config/neofetch/fetch-ssh.py"
fi
FETCHSH
    sudo chmod 0644 "$ROOT_MNT/etc/profile.d/99-nura-fetch.sh"
    sudo truncate -s 0 "$ROOT_MNT/etc/motd"
    # DNS-over-HTTPS via local dnscrypt-proxy (127.0.0.1:53). The picker
    # script tests provider endpoints and rewrites server_names on choice.
    if [ -f "$ROOT_MNT/etc/dnscrypt-proxy/dnscrypt-proxy.toml" ]; then
      sudo sed -i "s|^#\?[[:space:]]*server_names[[:space:]]*=.*|server_names = ['cloudflare']|" \
        "$ROOT_MNT/etc/dnscrypt-proxy/dnscrypt-proxy.toml"
    fi
    sudo tee "$ROOT_MNT/usr/local/bin/pilih-dns-doh" >/dev/null << 'PYEOF'
#!/usr/bin/env python3
"""Pilih DNS-over-HTTPS (DoH) yang jalan dari internet, lalu apply via dnscrypt-proxy lokal.

Contoh:
  sudo pilih-dns-doh            # tes semua + pilih interaktif (terminal)
  sudo pilih-dns-doh --test     # tes saja, tampilkan tabel
  sudo pilih-dns-doh cloudflare # langsung apply provider tsb
  sudo pilih-dns-doh --dot quad9      # apply provider via DNS-over-TLS (stubby)
  sudo pilih-dns-doh --dot-test       # tes endpoint DoT saja
  sudo pilih-dns-doh --plain google   # mode DNS biasa pakai IP provider
  sudo pilih-dns-doh --off      # kembali DNS biasa 1.1.1.1 + 8.8.8.8, proxy mati
"""
import json, os, re, shutil, socket, ssl, struct, subprocess, sys, time, urllib.request

PROVIDERS = [
    ("cloudflare", "https://cloudflare-dns.com/dns-query", "https://cloudflare-dns.com/dns-query?name=example.com&type=A", "1.1.1.1"),
    ("google", "https://dns.google/dns-query", "https://dns.google/resolve?name=example.com&type=A", "8.8.8.8"),
    ("quad9", "https://dns.quad9.net/dns-query", "https://dns.quad9.net/dns-query?name=example.com&type=A", "9.9.9.9"),
    ("adguard", "https://dns.adguard-dns.com/dns-query", "https://dns.adguard-dns.com/resolve?name=example.com&type=A", "94.140.14.14"),
    ("mullvad", "https://dns.mullvad.net/dns-query", "https://dns.mullvad.net/dns-query?name=example.com&type=A", "194.242.2.2"),
    ("cleanbrowsing", "https://doh.cleanbrowsing.org/doh/security-filter/", "https://doh.cleanbrowsing.org/doh/security-filter?name=example.com&type=A", "185.228.168.9"),
    ("dns.sb", "https://doh.dns.sb/dns-query", "https://doh.dns.sb/dns-query?name=example.com&type=A", "185.222.222.222"),
]
DOT_PROVIDERS = {
    "cloudflare": "cloudflare-dns.com",
    "google": "dns.google",
    "quad9": "dns.quad9.net",
    "adguard": "dns.adguard-dns.com",
    "mullvad": "dns.mullvad.net",
    "cleanbrowsing": "doh.cleanbrowsing.org",
    "opendns": "dns.opendns.com",
    "dns.sb": "dot.dns.sb",
    "switch.ch": "dns.switch.ch",
    "nextdns": "dns.nextdns.io",
}
RESOLV = "/etc/resolv.conf"
RESOLV_BAK = "/etc/resolv.conf.bak-doh"
TOML = "/etc/dnscrypt-proxy/dnscrypt-proxy.toml"
TOML_BAK = "/etc/dnscrypt-proxy/dnscrypt-proxy.toml.bak-pilihdns"
RESOLVERS_CACHE = "/var/cache/dnscrypt-proxy/public-resolvers.md"
SVC = "dnscrypt-proxy"

def http_get_json(url):
    req = urllib.request.Request(url, headers={"Accept": "application/dns-json", "User-Agent": "pilih-dns-doh/1.0"})
    with urllib.request.urlopen(req, timeout=8) as r:
        data = json.load(r)
    return bool(data.get("Answer"))

def http_wire(url):
    pkt = struct.pack("!HHHHHH", 0x1234, 0x0100, 1, 0, 0, 0)
    for part in ("example", "com"):
        pkt += bytes([len(part)]) + part.encode()
    pkt += b"\x00" + struct.pack("!HH", 1, 1)
    req = urllib.request.Request(url, data=pkt, headers={"Content-Type": "application/dns-message", "Accept": "application/dns-message", "User-Agent": "pilih-dns-doh/1.0"}, method="POST")
    with urllib.request.urlopen(req, timeout=8) as r:
        body = r.read()
    if len(body) < 12:
        return False
    _id, _flags, _qd, an = struct.unpack("!HHHH", body[:8])
    return an >= 1

def test_provider(entry):
    name, wire, js, plain = entry
    t0 = time.time()
    try:
        if http_get_json(js):
            return True, int((time.time() - t0) * 1000), "json"
    except Exception:
        pass
    t0 = time.time()
    try:
        if http_wire(wire):
            return True, int((time.time() - t0) * 1000), "wire"
    except Exception:
        pass
    return False, 0, ""

def test_all():
    results = []
    print(f"{'Provider':<16} {'Status':<10} {'Waktu':>8}  Cara")
    print("-" * 52)
    for e in PROVIDERS:
        ok, ms, how = test_provider(e)
        print(f"{e[0]:<16} {'OK' if ok else 'GAGAL':<10} {(str(ms) + 'ms') if ok else '-':>8}  {how}")
        results.append((e, ok, ms))
    return results

def load_resolver_names():
    txt = None
    try:
        txt = open(RESOLVERS_CACHE).read()
    except Exception:
        try:
            req = urllib.request.Request("https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/public-resolvers.md", headers={"User-Agent": "pilih-dns-doh/1.0"})
            with urllib.request.urlopen(req, timeout=15) as r:
                txt = r.read().decode()
        except Exception:
            return []
    return re.findall(r"^##\s+(\S+)", txt, re.M)

def dnscrypt_name(provider, names):
    def find(pred):
        for n in names:
            if pred(n):
                return n
        return None
    if provider == "cloudflare":
        return find(lambda n: n == "cloudflare")
    if provider == "google":
        return find(lambda n: n == "google")
    if provider == "quad9":
        return find(lambda n: n.startswith("quad9-doh-ip4-port443-filter-pri")) or find(lambda n: n.startswith("quad9-doh") and "ipv6" not in n)
    if provider == "adguard":
        return find(lambda n: n == "adguard-dns-doh") or find(lambda n: n == "adguard-dns")
    if provider == "mullvad":
        return find(lambda n: n.startswith("mullvad") and "ipv4" in n)
    if provider == "cleanbrowsing":
        return find(lambda n: n == "cleanbrowsing-adult-doh") or find(lambda n: n == "cleanbrowsing-adult")
    if provider == "dns.sb":
        return find(lambda n: n == "dns.sb") or find(lambda n: "dns-sb" in n)
    return None

def backup_resolv():
    if os.path.exists(RESOLV) and not os.path.exists(RESOLV_BAK):
        shutil.copy2(RESOLV, RESOLV_BAK)

def write_resolv(lines):
    backup_resolv()
    with open(RESOLV, "w") as f:
        f.writelines(lines)

def svc_restart():
    r = subprocess.run(["rc-service", SVC, "restart"], capture_output=True, text=True, timeout=40)
    return r.returncode == 0

def svc_stop():
    subprocess.run(["rc-service", SVC, "stop"], capture_output=True, timeout=20)
    subprocess.run(["rc-service", "stubby", "stop"], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "del", SVC, "default"], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "del", "stubby", "default"], capture_output=True, timeout=20)

def wait_ready():
    pkt = struct.pack("!HHHHHH", 0x1234, 0x0100, 1, 0, 0, 0)
    for part in ("example", "com"):
        pkt += bytes([len(part)]) + part.encode()
    pkt += b"\x00" + struct.pack("!HH", 1, 1)
    for _ in range(12):
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.settimeout(3)
            s.sendto(pkt, ("127.0.0.1", 53))
            s.recvfrom(2048)
            s.close()
            return True
        except Exception:
            time.sleep(1)
    return False

def verify_local():
    code = "import socket; print(socket.gethostbyname('example.com'))"
    for _ in range(3):
        try:
            r = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, timeout=15)
            if r.returncode == 0 and r.stdout.strip():
                return True
        except Exception:
            pass
        time.sleep(2)
    return False

def apply_doh(entry):
    name, wire, js, plain = entry
    ok, ms, how = test_provider(entry)
    print(f"[{name}] tes DoH: {'OK ' + str(ms) + 'ms (' + how + ')' if ok else 'GAGAL'}")
    if not ok:
        print("Gagal: endpoint DoH provider ini tidak terjangkau/berhasil. Tidak diterapkan.")
        return 1
    sname = dnscrypt_name(name, load_resolver_names())
    if not sname:
        print(f"Gagal: dnscrypt-proxy tidak punya server untuk '{name}' di daftar resolver saat ini.")
        return 1
    if not os.path.exists(TOML_BAK):
        shutil.copy2(TOML, TOML_BAK)
    txt = open(TOML).read()
    txt2, n = re.subn(r"^#?\s*server_names\s*=.*$", f"server_names = ['{sname}']", txt, count=1, flags=re.M)
    if n == 0:
        print("Gagal: baris server_names tidak ditemukan di dnscrypt-proxy.toml")
        return 1
    txt2, _n = re.subn(r"^#?\s*listen_addresses\s*=.*$", "listen_addresses = ['127.0.0.1:53']", txt2, count=1, flags=re.M)
    open(TOML, "w").write(txt2)
    subprocess.run(["rc-service", "stubby", "stop"], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "del", "stubby", "default"], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "add", SVC, "default"], capture_output=True, timeout=20)
    if not svc_restart():
        print(f"Gagal: service {SVC} tidak bisa restart. Cek: rc-service {SVC} status")
        return 1
    if not wait_ready():
        print("Gagal: proxy lokal tidak kunjung menjawab di 127.0.0.1:53 setelah restart.")
        return 1
    write_resolv(["nameserver 127.0.0.1\n"])
    if verify_local():
        print(f"BERHASIL: DNS sekarang lewat DoH lokal (127.0.0.1) -> {name} (dnscrypt: {sname})")
        return 0
    print("Gagal verifikasi resolusi lokal, rollback resolv.conf.")
    if os.path.exists(RESOLV_BAK):
        shutil.copy2(RESOLV_BAK, RESOLV)
    svc_restart()
    return 1

def test_dot_provider(name, host):
    t0 = time.time()
    try:
        ip = socket.gethostbyname(host)
    except Exception:
        return False, int((time.time() - t0) * 1000), ""
    pkt = struct.pack("!HHHHHH", 0x1234, 0x0100, 1, 0, 0, 0)
    for part in ("example", "com"):
        pkt += bytes([len(part)]) + part.encode()
    pkt += b"\x00" + struct.pack("!HH", 1, 1)
    try:
        ctx = ssl.create_default_context()
        raw = socket.create_connection((ip, 853), timeout=6)
        ss = ctx.wrap_socket(raw, server_hostname=host)
        ss.settimeout(6)
        ss.sendall(struct.pack("!H", len(pkt)) + pkt)
        hdr = b""
        while len(hdr) < 2:
            chunk = ss.recv(2 - len(hdr))
            if not chunk:
                raise ConnectionError("eof")
            hdr += chunk
        ln = struct.unpack("!H", hdr)[0]
        data = b""
        while len(data) < ln:
            chunk = ss.recv(ln - len(data))
            if not chunk:
                break
            data += chunk
        ss.close()
        if len(data) >= 8 and struct.unpack("!H", data[6:8])[0] >= 1:
            return True, int((time.time() - t0) * 1000), "dot"
    except Exception:
        pass
    return False, int((time.time() - t0) * 1000), ""

def test_dot_all():
    results = []
    print(f"{'Provider':<16} {'Status':<10} {'Waktu':>8}  Host DoT")
    print("-" * 62)
    for name, host in DOT_PROVIDERS.items():
        ok, ms, how = test_dot_provider(name, host)
        print(f"{name:<16} {'OK' if ok else 'GAGAL':<10} {(str(ms) + 'ms') if ok else '-':>8}  {host}")
        results.append((name, ok, ms))
    return results

def write_stubby_config(ip, tls_name):
    src = "/etc/stubby/stubby.yml"
    bak = "/etc/stubby/stubby.yml.bak-pilihdns"
    try:
        txt = open(src).read()
    except Exception:
        return False
    marker = "\nupstream_recursive_servers:"
    idx = txt.find(marker)
    if idx == -1:
        return False
    if not os.path.exists(bak):
        shutil.copy2(src, bak)
    head = txt[:idx + 1] + "upstream_recursive_servers:\n"
    new = head + f'  - address_data: {ip}\n    tls_auth_name: "{tls_name}"\n'
    open(src, "w").write(new)
    return True

def apply_dot_provider(name):
    host = DOT_PROVIDERS.get(name)
    if not host:
        print(f"Provider DoT tidak dikenal: {name}")
        print("Daftar: " + ", ".join(DOT_PROVIDERS.keys()))
        return 2
    ok, ms, how = test_dot_provider(name, host)
    print(f"[{name}] tes DoT: {'OK ' + str(ms) + 'ms' if ok else 'GAGAL'}")
    if not ok:
        print("Gagal: endpoint DoT provider ini tidak terjangkau/berhasil. Tidak diterapkan.")
        return 1
    try:
        ip = socket.gethostbyname(host)
    except Exception as e:
        print(f"Gagal resolve {host}: {e}")
        return 1
    subprocess.run(["rc-service", SVC, "stop"], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "del", SVC, "default"], capture_output=True, timeout=20)
    if not write_stubby_config(ip, host):
        print("Gagal: section upstream_recursive_servers tidak ditemukan di stubby.yml")
        subprocess.run(["rc-update", "add", SVC, "default"], capture_output=True, timeout=20)
        svc_restart()
        return 1
    for _bin in ("/usr/bin/stubby", "/usr/sbin/stubby"):
        if os.path.exists(_bin):
            subprocess.run(["setcap", "cap_net_bind_service=+ep", _bin], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "add", "stubby", "default"], capture_output=True, timeout=20)
    r = subprocess.run(["rc-service", "stubby", "restart"], capture_output=True, text=True, timeout=40)
    if r.returncode != 0:
        print("Gagal: service stubby tidak bisa restart. Cek: rc-service stubby status")
        subprocess.run(["rc-update", "del", "stubby", "default"], capture_output=True, timeout=20)
        subprocess.run(["rc-update", "add", SVC, "default"], capture_output=True, timeout=20)
        svc_restart()
        return 1
    if not wait_ready():
        print("Gagal: proxy lokal tidak kunjung menjawab di 127.0.0.1:53 setelah restart stubby.")
        if os.path.exists(RESOLV_BAK):
            shutil.copy2(RESOLV_BAK, RESOLV)
        subprocess.run(["rc-service", "stubby", "stop"], capture_output=True, timeout=20)
        subprocess.run(["rc-update", "del", "stubby", "default"], capture_output=True, timeout=20)
        subprocess.run(["rc-update", "add", SVC, "default"], capture_output=True, timeout=20)
        svc_restart()
        return 1
    write_resolv(["nameserver 127.0.0.1\n"])
    if verify_local():
        print(f"BERHASIL: DNS sekarang lewat DoT lokal (127.0.0.1) -> {name} (stubby: {host} {ip})")
        return 0
    print("Gagal verifikasi resolusi lokal, rollback ke konfigurasi sebelumnya.")
    if os.path.exists(RESOLV_BAK):
        shutil.copy2(RESOLV_BAK, RESOLV)
    subprocess.run(["rc-service", "stubby", "stop"], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "del", "stubby", "default"], capture_output=True, timeout=20)
    subprocess.run(["rc-update", "add", SVC, "default"], capture_output=True, timeout=20)
    svc_restart()
    return 1

def apply_plain(plain):
    if plain != "1.1.1.1":
        write_resolv([f"nameserver {plain}\n", "nameserver 1.1.1.1\n"])
    else:
        write_resolv(["nameserver 1.1.1.1\n", "nameserver 8.8.8.8\n"])
    svc_stop()
    print(f"BERHASIL: DNS biasa (tanpa proxy) -> {plain}")
    return 0

def need_root():
    if os.geteuid() != 0:
        print("Butuh root untuk apply. Jalankan: sudo pilih-dns-doh ...")
        return False
    return True

def main(argv):
    args = argv[1:]
    if "--list" in args or "-l" in args:
        for e in PROVIDERS:
            print(f"{e[0]:<16} {e[1]}  (IP biasa: {e[3]})")
        return 0
    if "--test" in args or "-t" in args:
        test_all()
        return 0
    if "--off" in args:
        if not need_root(): return 1
        return apply_plain("1.1.1.1")
    if "--plain" in args:
        if not need_root(): return 1
        idx = args.index("--plain")
        if idx + 1 >= len(args):
            print("Pakai: sudo pilih-dns-doh --plain <provider>")
            return 2
        name = args[idx + 1]
        e = next((x for x in PROVIDERS if x[0] == name), None)
        if not e:
            print(f"Provider tidak dikenal: {name}"); return 2
        return apply_plain(e[3])
    if "--dot-test" in args:
        test_dot_all()
        return 0
    if "--dot" in args:
        idx = args.index("--dot")
        if idx + 1 < len(args):
            if not need_root(): return 1
            return apply_dot_provider(args[idx + 1])
        results = test_dot_all()
        if not sys.stdin.isatty():
            print("\nPakai: sudo pilih-dns-doh --dot <provider>")
            return 0
        if not need_root(): return 1
        if not any(ok for _n, ok, _m in results):
            print("Tidak ada provider DoT yang lolos tes.")
            return 1
        print("\nKetik nama provider DoT untuk apply (Enter = batal):")
        try:
            choice = input("> ").strip()
        except EOFError:
            return 0
        if not choice:
            print("Batal.")
            return 0
        return apply_dot_provider(choice)
    if args:
        name = args[0]
        e = next((x for x in PROVIDERS if x[0] == name), None)
        if not e:
            print(f"Provider tidak dikenal: {name}")
            print("Daftar: " + ", ".join(x[0] for x in PROVIDERS))
            return 2
        if not need_root(): return 1
        return apply_doh(e)
    results = test_all()
    if not sys.stdin.isatty():
        print("\nPakai: sudo pilih-dns-doh <provider> untuk apply, atau --test untuk tes saja.")
        return 0
    if not need_root():
        return 1
    ok_names = [e[0] for e, ok, ms in results if ok]
    if not ok_names:
        print("Tidak ada provider yang lolos tes.")
        return 1
    print("\nKetik nama provider untuk apply (Enter = batal):")
    try:
        choice = input("> ").strip()
    except EOFError:
        return 0
    if not choice:
        print("Batal.")
        return 0
    e = next((x for x in PROVIDERS if x[0] == choice), None)
    if not e:
        print(f"Provider tidak dikenal: {choice}")
        return 2
    return apply_doh(e)

if __name__ == "__main__":
    sys.exit(main(sys.argv))
PYEOF
    sudo chmod 0755 "$ROOT_MNT/usr/local/bin/pilih-dns-doh"
    if [ -f "$ROOT_MNT/etc/init.d/dnscrypt-proxy" ]; then
      sudo ln -sf /etc/init.d/dnscrypt-proxy \
        "$ROOT_MNT/etc/runlevels/default/dnscrypt-proxy"
    fi


    # Wi-Fi userspace settings intentionally omitted: the previous baked
    # GL-INET profile, NM powersave-off default, wifi-keepalive service
    # and wcn-recovery dispatcher did not work, so all of it is removed
    # and stock NetworkManager defaults apply. Networks are configured
    # manually after flashing (nmcli/nmtui on the console or over USB).
    # Also drop the device package's own NM Wi-Fi tweaks shipped in
    # the image (MAC cloning/randomization and PMF overrides).
    sudo rm -f "$ROOT_MNT/etc/NetworkManager/conf.d/mac.conf" \
      "$ROOT_MNT/etc/NetworkManager/conf.d/disable-pmf.conf" \
      "$ROOT_MNT/etc/NetworkManager/conf.d/70-wifi-mac.conf" \
      "$ROOT_MNT/etc/NetworkManager/conf.d/99-wifi-powersave-off.conf" \
      2>/dev/null || true

    # USB network sharing Oppo -> host over the gadget link (NAT).
    # Remove the reverse-direction default route the gadget script adds.
    sudo sed -i '/default via 172.16.42.2/d; /nameserver 8.8.8.8/d' \
      "$ROOT_MNT/usr/bin/setup-usb-gadget.sh" 2>/dev/null || true
    # Samsung J7 Prime host has CONFIG_USB_NET_CDCETHER=y but no RNDIS host
    # driver: make the gadget expose CDC ECM instead of RNDIS.
    sudo sed -i 's/rndis/ecm/g' \
      "$ROOT_MNT/usr/bin/setup-usb-gadget.sh" 2>/dev/null || true
    # Low-priority USB default route: used when no Wi-Fi default exists, so a
    # host that NATs (e.g. GL.iNet Mango repeater) can provide internet over USB.
    sudo sed -i '/log "Adding default route via 172.16.42.2\.\.\."/a\    ip route replace default via 172.16.42.2 dev "$IFACE" metric 21000 2>/dev/null || true' \
      "$ROOT_MNT/usr/bin/setup-usb-gadget.sh" 2>/dev/null || true
    # Align unudhcpd with the gadget IP (defaults are 172.16.41.1/172.16.42.2).
    sudo tee "$ROOT_MNT/etc/conf.d/unudhcpd.usb0" >/dev/null << 'UDHCP'
UNUDHCPD_SERVER="172.16.42.1"
UNUDHCPD_CLIENT="172.16.42.2"
UDHCP
    sudo chmod 0644 "$ROOT_MNT/etc/conf.d/unudhcpd.usb0"
    # Keep DNS working over USB or Wi-Fi (NM must not overwrite resolv.conf).
    sudo install -d -m 0755 "$ROOT_MNT/etc/NetworkManager/conf.d"
    sudo tee "$ROOT_MNT/etc/NetworkManager/conf.d/99-dns-static.conf" >/dev/null << 'DNSN'
[main]
dns=none
DNSN
    sudo tee "$ROOT_MNT/etc/resolv.conf" >/dev/null << 'RESOLV'
nameserver 127.0.0.1
RESOLV
    sudo chmod 0644 \
      "$ROOT_MNT/etc/NetworkManager/conf.d/99-dns-static.conf" \
      "$ROOT_MNT/etc/resolv.conf"
    sudo tee "$ROOT_MNT/etc/init.d/usb-nat" >/dev/null << 'NATD'
#!/sbin/openrc-run
description="USB NAT sharing (usb0 -> wlan0)"

depend() {
	need net
	after networkmanager usb-gadget
}

start() {
	ebegin "Enabling USB NAT forwarding"
	echo 1 > /proc/sys/net/ipv4/ip_forward
	iptables -t nat -C POSTROUTING -s 172.16.42.0/24 -o wlan0 -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -s 172.16.42.0/24 -o wlan0 -j MASQUERADE
	iptables -C FORWARD -i usb0 -o wlan0 -j ACCEPT 2>/dev/null || iptables -A FORWARD -i usb0 -o wlan0 -j ACCEPT
	iptables -C FORWARD -o usb0 -i wlan0 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || iptables -A FORWARD -o usb0 -i wlan0 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
	eend 0
}
NATD
    sudo chmod 0755 "$ROOT_MNT/etc/init.d/usb-nat"
    sudo ln -sf /etc/init.d/usb-nat \
      "$ROOT_MNT/etc/runlevels/default/usb-nat"
    # Enable USB ECM gadget at boot (service exists in rootfs but was not in any runlevel)
    if [ -f "$ROOT_MNT/etc/init.d/usb-gadget" ]; then
      sudo ln -sf /etc/init.d/usb-gadget \
        "$ROOT_MNT/etc/runlevels/default/usb-gadget"
    fi

    sudo sync
    sudo umount "$ROOT_MNT"
    echo "Console overlay + ownership/runtime fixes applied to rootfs"
  else
    echo "warning: could not mount rootfs for console overlay (skipping)" >&2
  fi
else
  echo "warning: no passwordless sudo, skipping console overlay" >&2
fi

# --- Collect outputs + assemble flashable zips ---
# The raw rootfs image stays in work/ (NOT in out/): it is ~1.8 GB and would
# double the artifact size. It is embedded in the AIO zip instead.
mkdir -p "$OUT"
cp -L "$EXP/vmlinuz" "$OUT/"
cp -L "$EXP/initramfs" "$OUT/"
cp -L "$EXP/dtbs/msm8916-oppo-a37.dtb" "$OUT/"

# ---------------------------------------------------------------------------
# Zip 1/2: AIO flash = installer (lk2nd + pmOS_boot) + rootfs, one file.
# The rootfs image is split into ${CHUNK_MB} MiB entries and written chunk by
# chunk, because TWRP's /tmp is tmpfs: unpacking a ~2 GB image there fails.
# ---------------------------------------------------------------------------
AIO_STAGE="$ROOT/work/aio-staging"
rm -rf "$AIO_STAGE"
mkdir -p "$AIO_STAGE/META-INF/com/google/android" \
         "$AIO_STAGE/pmos_boot/extlinux" "$AIO_STAGE/rootfs"

cp "$PORT_CLONE/twrp_installer/lk2nd.img" "$AIO_STAGE/"
cp -L "$EXP/vmlinuz" "$AIO_STAGE/pmos_boot/"
cp -L "$EXP/initramfs" "$AIO_STAGE/pmos_boot/"
cp -L "$EXP/dtbs/msm8916-oppo-a37.dtb" "$AIO_STAGE/pmos_boot/"
cp "$PORT_CLONE/twrp_installer/pmos_boot/extlinux/extlinux.conf" \
   "$AIO_STAGE/pmos_boot/extlinux/extlinux.conf"

CHUNK_MB=64
rm -f "$AIO_STAGE"/rootfs/part*
split -b "${CHUNK_MB}M" -d -a 3 "$EXP/oppo-a37f-root.img" \
      "$AIO_STAGE/rootfs/part"
N_CHUNKS=$(find "$AIO_STAGE/rootfs" -name 'part*' | wc -l)
echo "rootfs split into $N_CHUNKS chunks of ${CHUNK_MB} MiB"

cat > "$AIO_STAGE/META-INF/com/google/android/update-binary" << 'UB'
#!/sbin/sh
# AIO installer for OPPO A37f pmOS (console): lk2nd + pmOS_boot + rootfs.
# No reboot is issued on purpose: reboot manually when the script finishes.
OUTFD=$2
ZIPFILE=$3
ui_print() { echo -e "ui_print $1\nui_print" > /proc/self/fd/$OUTFD; }

CHUNK_MB=__CHUNK_MB__
N_CHUNKS=__N_CHUNKS__

BOOT_DEV=${BOOT_DEV:-/dev/block/bootdevice/by-name/system}
ROOT_DEV=${ROOT_DEV:-/dev/block/bootdevice/by-name/userdata}
TMP=/tmp/pmos_aio

UNZIP="unzip"
command -v unzip >/dev/null 2>&1 || UNZIP="busybox unzip"

die() { ui_print "! $1"; rm -rf "$TMP"; ui_print "  Berhenti. Tidak ada reboot otomatis."; exit 1; }

# Read a filesystem UUID straight from the ext4 superblock (offset 1024+0x68)
# instead of blkid/tune2fs, which the old TWRP e2fsprogs cannot read on images
# using orphan_file/metadata_csum_seed/64bit.
uuid_raw() {
  HEX=$(dd if="$1" bs=1 skip=$((1024+0x68)) count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')
  if [ "${#HEX}" -eq 32 ]; then
    echo "$HEX" | sed 's/\(........\)\(....\)\(....\)\(....\)\(............\)/\1-\2-\3-\4-\5/'
  fi
}

ui_print "========================================"
ui_print "  OPPO A37f pmOS console - AIO flash    "
ui_print "  (boot + rootfs dalam 1 zip)          "
ui_print "========================================"

rm -rf "$TMP"
mkdir -p "$TMP/pmos_boot/extlinux" "$TMP/rootfs"

ui_print "- Extract file boot..."
$UNZIP -o -d "$TMP" "$ZIPFILE" \
  lk2nd.img pmos_boot/vmlinuz pmos_boot/initramfs \
  pmos_boot/msm8916-oppo-a37.dtb pmos_boot/extlinux/extlinux.conf \
  >/dev/null 2>&1
for f in lk2nd.img pmos_boot/vmlinuz pmos_boot/initramfs \
         pmos_boot/msm8916-oppo-a37.dtb pmos_boot/extlinux/extlinux.conf; do
  [ -f "$TMP/$f" ] || die "File $f tidak ada di zip (zip tidak lengkap)."
done

ui_print "- Flash lk2nd ke boot..."
dd if="$TMP/lk2nd.img" of=/dev/block/bootdevice/by-name/boot bs=4096 2>/dev/null \
  || die "Gagal menulis lk2nd ke boot."
ui_print "  -> ok"

ui_print "- Format pmOS_boot (system) ext2..."
umount "$BOOT_DEV" 2>/dev/null
mke2fs -t ext2 -F -L pmOS_boot "$BOOT_DEV" >/dev/null 2>&1 \
  || die "Gagal format pmOS_boot."
mkdir -p /tmp/pmos_boot_mnt
mount -t ext2 "$BOOT_DEV" /tmp/pmos_boot_mnt 2>/dev/null \
  || mount "$BOOT_DEV" /tmp/pmos_boot_mnt 2>/dev/null \
  || die "Gagal mount pmOS_boot."
cp -r "$TMP/pmos_boot/." /tmp/pmos_boot_mnt/ || die "Gagal copy file boot."
ui_print "  -> kernel/initramfs/dtb terpasang"

# TWRP may have /data mounted rw (ext4). Writing raw while it is mounted
# would let the kernel's page cache overwrite our freshly written rootfs.
ui_print "- Unmount /data sebelum tulis userdata..."
umount /data 2>/dev/null
umount /data 2>/dev/null
umount -l /data 2>/dev/null
umount "$ROOT_DEV" 2>/dev/null
if grep -q " /data " /proc/mounts 2>/dev/null; then
  die "/data masih ter-mount. Di TWRP: Mount -> hilangkan centang Data, lalu flash ulang."
fi

ui_print "- Tulis rootfs ke userdata ($N_CHUNKS x ${CHUNK_MB}MB)"
# >>> ROOTFS-LOOP
i=0
while [ "$i" -lt "$N_CHUNKS" ]; do
  NN=$(printf '%03d' "$i")
  PART="$TMP/rootfs/part$NN"
  rm -f "$PART"
  $UNZIP -o -d "$TMP" "$ZIPFILE" "rootfs/part$NN" >/dev/null 2>&1
  [ -s "$PART" ] || die "Gagal extract rootfs/part$NN dari zip."
  SZ=$(wc -c < "$PART" | tr -d ' ')
  ui_print "  -> part$NN: $SZ bytes @ $((i*CHUNK_MB))MB"
  # TWRP's busybox dd is built WITHOUT conv= support ("conv option
  # disabled"), so no conv=notrunc here. Plain dd on a block device is
  # fine (no truncation happens for block devices).
  ERR=$(dd if="$PART" of="$ROOT_DEV" bs=1048576 seek=$((i*CHUNK_MB)) 2>&1) \
    || die "dd gagal di part$NN: $ERR"
  rm -f "$PART"
  i=$((i+1))
done
# <<< ROOTFS-LOOP
sync
ui_print "  -> rootfs selesai"

ui_print "- Resize filesystem rootfs ke ukuran partisi..."
if command -v resize2fs >/dev/null 2>&1; then
  if resize2fs "$ROOT_DEV" >/tmp/pmos_resize.log 2>&1; then
    ui_print "  -> resize ok"
  else
    ui_print "  ! resize2fs TWRP gagal, service resize-root akan resize saat boot pertama."
  fi
else
  ui_print "  ! resize2fs tidak ada di TWRP, service resize-root akan resize saat boot pertama."
fi
sync

ui_print "- Fix UUID di extlinux.conf..."
BOOT_UUID=$(uuid_raw "$BOOT_DEV")
ROOT_UUID=$(uuid_raw "$ROOT_DEV")
ui_print "  -> Boot UUID: ${BOOT_UUID:-GAGAL}"
ui_print "  -> Root UUID: ${ROOT_UUID:-GAGAL}"
if [ -n "$BOOT_UUID" ] && [ -n "$ROOT_UUID" ]; then
  sed -i "s/pmos_boot_uuid=[^ ]*/pmos_boot_uuid=$BOOT_UUID/g" /tmp/pmos_boot_mnt/extlinux/extlinux.conf
  sed -i "s/pmos_root_uuid=[^ ]*/pmos_root_uuid=$ROOT_UUID/g" /tmp/pmos_boot_mnt/extlinux/extlinux.conf
  ui_print "  -> extlinux.conf sudah diperbarui"
else
  ui_print "! UUID tidak terbaca. Flash pmos-oppo-a37f-fix-uuid.zip"
  ui_print "  sebelum reboot, kalau tidak boot akan gagal cari rootfs."
fi

sync
umount /tmp/pmos_boot_mnt 2>/dev/null
rm -rf "$TMP"

ui_print ""
ui_print "========================================"
ui_print " Selesai. TIDAK reboot otomatis.       "
ui_print " 1. Reboot -> System                   "
ui_print " 2. Keyboard: buffyboard di layar      "
ui_print "========================================"
ui_print "TWRP 'Failed to mount /data' = normal."
exit 0
UB
sed -i "s/__CHUNK_MB__/$CHUNK_MB/; s/__N_CHUNKS__/$N_CHUNKS/" \
  "$AIO_STAGE/META-INF/com/google/android/update-binary"
chmod +x "$AIO_STAGE/META-INF/com/google/android/update-binary"

(cd "$AIO_STAGE" && zip -q -r -6 "$OUT/pmos-oppo-a37f-console-flash.zip" \
  META-INF lk2nd.img pmos_boot rootfs)
# Free the ~1.8 GB of chunks again: no point keeping them for the upload.
rm -rf "$AIO_STAGE/rootfs"

# ---------------------------------------------------------------------------
# Zip 2/2: standalone UUID fixer (only writes extlinux.conf on pmOS_boot)
# ---------------------------------------------------------------------------
UUID_STAGE="$ROOT/work/uuid-staging"
rm -rf "$UUID_STAGE"
mkdir -p "$UUID_STAGE/META-INF/com/google/android"
cp "$ROOT/scripts/fix-uuid.sh" \
   "$UUID_STAGE/META-INF/com/google/android/update-binary"
chmod +x "$UUID_STAGE/META-INF/com/google/android/update-binary"
(cd "$UUID_STAGE" && zip -q -r -9 "$OUT/pmos-oppo-a37f-fix-uuid.zip" META-INF)

cat > "$OUT/FLASH-README.txt" << README
OPPO A37f - postmarketOS console+buffyboard (TM NT35521S panel)
=================================================

1) pmos-oppo-a37f-console-flash.zip  (installer + rootfs, 1 zip)
   - flash lk2nd ke partisi boot
   - format pmOS_boot (system) ke ext2, copy kernel/initramfs/dtb
   - tulis rootfs ke userdata (chunk ${CHUNK_MB} MB, isi zip)
   - perbarui UUID di extlinux.conf
   - resize filesystem rootfs ke ukuran partisi userdata (otomatis;
     kalau resize2fs TWRP gagal, diulang saat boot pertama)
   Taruh di OTG (/usb-otg/pmos-tty/), flash dari TWRP, reboot manual.
   Perkiraan 5-15 menit: JANGAN cabut OTG.

2) pmos-oppo-a37f-fix-uuid.zip  (perbaikan UUID saja)
   Hanya dipakai kalau boot gagal karena UUID (kernel panic
   "Unable to mount root fs", atau extlinux UUID salah).
   Tidak menulis apa pun selain extlinux.conf.

Login : user / $PMOS_PASSWORD
Keyboard layar: buffyboard di bagian bawah layar console
Login utama  : SSH lewat USB (172.16.42.1) atau console lokal

Catatan: pesan TWRP "Failed to mount '/data'" normal - abaikan.
README

(cd "$OUT" && sha256sum pmos-oppo-a37f-console-flash.zip \
  pmos-oppo-a37f-fix-uuid.zip > SHA256SUMS)

echo "Done. Artifacts in $OUT:"
ls -lh "$OUT"
echo "Flash order: pmos-oppo-a37f-console-flash.zip -> reboot manual."
echo "Only if boot complains about the root UUID: pmos-oppo-a37f-fix-uuid.zip."
echo "User login: user / $PMOS_PASSWORD (uid is taken from /etc/passwd)."
