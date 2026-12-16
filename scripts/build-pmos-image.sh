#!/usr/bin/env bash
# Build a full postmarketOS image for the OPPO A37 (oppo-a37f) with:
#   - UI "sxmo-de-sway" (SXMO with on-screen keyboard, larger fonts)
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
EXTRA_PACKAGES="openssh,tmux,vim,nano,less,curl,wget,git,htop,usbutils,util-linux,shadow"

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
python3 - "$KERNEL_APORT/APKBUILD" "$KERNEL_APORT/panel-oppo-a37-tm-nt35521s.c" <<'PY'
import hashlib, sys

apkbuild_path, driver_path = sys.argv[1], sys.argv[2]
text = open(apkbuild_path).read()
driver_name = "panel-oppo-a37-tm-nt35521s.c"

def sub_once(old, new, what):
    global text
    assert text.count(old) == 1, f"expected exactly 1 occurrence for {what}, got {text.count(old)}"
    text = text.replace(old, new)

# 1. add the driver file to source=
sub_once("\tpanel-oppo-a37-boe-ili9881c.c\n",
         "\tpanel-oppo-a37-boe-ili9881c.c\n\t" + driver_name + "\n",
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
         + "\tsed -i 's/oppo,a37-boe-ili9881c/oppo,a37-tm-nt35521s/' arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts\n",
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

# --- Configure the build: device + TTY-only UI ---
pmbootstrap config device oppo-a37f || fail_tail "pmbootstrap config device"
pmbootstrap config ui sxmo-de-sway || fail_tail "pmbootstrap config ui"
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

# --- Enlarge fonts (SXMO on-screen keyboard + terminal) ---
# Mount the freshly exported rootfs and drop in SXMO/foot config. This is
# best-effort: if loop mounting is unavailable we keep going.
FONT_OVERLAY="$ROOT/work/font-overlay"
rm -rf "$FONT_OVERLAY"
mkdir -p "$FONT_OVERLAY/home/user/.config/sxmo" \
         "$FONT_OVERLAY/home/user/.config/foot" \
         "$FONT_OVERLAY/etc/conf.d"
cat > "$FONT_OVERLAY/home/user/.config/sxmo/profile" << 'EOF'
# Larger on-screen keyboard (wvkbd) for the 720p A37 panel
export SXMO_KEYBOARD_ARGS="--fn 'Monospace 22'"
EOF
cat > "$FONT_OVERLAY/home/user/.config/foot/foot.ini" << 'EOF'
[main]
font=Monospace:size=14
EOF
cat > "$FONT_OVERLAY/etc/conf.d/consolefont" << 'EOF'
consolefont="ter-v32b"
EOF
cat > "$FONT_OVERLAY/etc/conf.d/keymaps" << 'EOF'
keymap="us"
windowkeys="YES"
extended_keymaps=""
EOF
if sudo -n true 2>/dev/null; then
  ROOT_MNT="$ROOT/work/rootfs-mnt"
  rm -rf "$ROOT_MNT"; mkdir -p "$ROOT_MNT"
  if sudo mount -o loop,rw "$EXP/oppo-a37f-root.img" "$ROOT_MNT"; then
    sudo cp -a "$FONT_OVERLAY/." "$ROOT_MNT/"
    # cp -a also copies the staging dirs' owner (runner UID 1001) onto
    # /home, /etc and /etc/conf.d. Restore correct ownership or the
    # unprivileged user cannot create /home/user/.local at login.
    sudo chown root:root "$ROOT_MNT/home" "$ROOT_MNT/etc" \
        "$ROOT_MNT/etc/conf.d" \
        "$ROOT_MNT/etc/conf.d/consolefont" \
        "$ROOT_MNT/etc/conf.d/keymaps" 2>/dev/null || true
    sudo chown 1000:1000 "$ROOT_MNT/home/user" 2>/dev/null || true
    sudo chown -R 1000:1000 "$ROOT_MNT/home/user/.config" 2>/dev/null || true
    sudo chmod 0755 "$ROOT_MNT/home/user" 2>/dev/null || true
    sudo sync
    sudo umount "$ROOT_MNT"
    echo "Font overlay applied to rootfs"
  else
    echo "warning: could not mount rootfs for font overlay (skipping)" >&2
  fi
else
  echo "warning: no passwordless sudo, skipping font overlay" >&2
fi

# --- Collect outputs + assemble a TWRP installer zip ---
mkdir -p "$OUT"
cp -L "$EXP/oppo-a37f-root.img" "$OUT/"
cp -L "$EXP/vmlinuz" "$OUT/"
cp -L "$EXP/initramfs" "$OUT/"
cp -L "$EXP/dtbs/msm8916-oppo-a37.dtb" "$OUT/"

STAGE="$ROOT/work/installer-staging"
rm -rf "$STAGE"
mkdir -p "$STAGE/pmos_boot"
cp -r "$PORT_CLONE/twrp_installer/META-INF" "$STAGE/"
cp "$PORT_CLONE/twrp_installer/lk2nd.img" "$STAGE/"
cp -L "$EXP/vmlinuz" "$STAGE/pmos_boot/"
cp -L "$EXP/initramfs" "$STAGE/pmos_boot/"
cp -L "$EXP/dtbs/msm8916-oppo-a37.dtb" "$STAGE/pmos_boot/"
mkdir -p "$STAGE/pmos_boot/extlinux"
cp "$PORT_CLONE/twrp_installer/pmos_boot/extlinux/extlinux.conf" \
	"$STAGE/pmos_boot/extlinux/extlinux.conf"

# All-in-one updater-binary: flash boot/lk2nd+boot files, fix extlinux UUIDs,
# then flash rootfs image if oppo-a37f-root.img is found nearby (SD/OTG/same folder).
cat > "$STAGE/META-INF/com/google/android/update-binary" << 'UB'
#!/sbin/sh
OUTFD=$2
ZIPFILE=$3
ui_print() { echo -e "ui_print $1\nui_print" > /proc/self/fd/$OUTFD; }

ui_print "========================================"
ui_print "  OPPO A37f pmOS AIO installer          "
ui_print "========================================"
ui_print ""

ui_print "- Extracting files..."
mkdir -p /tmp/pmos_install
unzip -o "$ZIPFILE" -d /tmp/pmos_install > /dev/null

ui_print "- Flashing lk2nd to boot partition..."
dd if=/tmp/pmos_install/lk2nd.img of=/dev/block/bootdevice/by-name/boot bs=4096

ui_print "- Formatting system partition (pmOS_boot) to ext2..."
umount /dev/block/bootdevice/by-name/system 2>/dev/null
mke2fs -t ext2 -L pmOS_boot /dev/block/bootdevice/by-name/system

ui_print "- Installing kernel, initramfs, and dtb..."
mkdir -p /tmp/pmos_boot_mnt
mount -t ext2 /dev/block/bootdevice/by-name/system /tmp/pmos_boot_mnt
cp -r /tmp/pmos_install/pmos_boot/* /tmp/pmos_boot_mnt/

BOOT_UUID=$(blkid /dev/block/bootdevice/by-name/system | grep -o 'UUID="[^"]*"' | cut -d'"' -f2)
ui_print "  -> Boot UUID: ${BOOT_UUID:-unknown}"

# find rootfs image
IMG=""
# Only search external storage (OTG/SD): reading the image from internal
# storage risks dd overwriting the file while it is being read.
for d in /external_sd /external_sd/pmos-tty /external_sd/Download /usb_otg /usb_otg/pmos-tty /usb_otg/Download /usb-otg /usb-otg/pmos-tty /usbotg /usbotg/pmos-tty /sdcard1 /sdcard1/pmos-tty /sdcard1/Download; do
  if [ -f "$d/oppo-a37f-root.img" ]; then IMG="$d/oppo-a37f-root.img"; break; fi
done
if [ -z "$IMG" ]; then
  ZIPDIR=$(dirname "$ZIPFILE")
  [ -f "$ZIPDIR/oppo-a37f-root.img" ] && IMG="$ZIPDIR/oppo-a37f-root.img"
fi

if [ -n "$IMG" ]; then
  ui_print "- Found rootfs: $IMG"
  ui_print "- Flashing rootfs to userdata (WIPE)..."
  dd if="$IMG" of=/dev/block/bootdevice/by-name/userdata bs=1048576
  RC=$?
  sync
  if [ "$RC" -ne 0 ]; then
    ui_print "! dd rootfs gagal (exit $RC)"
    umount /tmp/pmos_boot_mnt 2>/dev/null
    exit 1
  fi
  ui_print "  -> rootfs flashed"
else
  ui_print "! oppo-a37f-root.img TIDAK ditemukan."
  ui_print "  Boot+extlinux tetap dipasang."
  ui_print "  Taruh oppo-a37f-root.img di OTG/SD (BUKAN internal)."
  ui_print "  Flash rootfs manual lalu jalankan zip fix-uuid."
fi

# fix UUIDs AFTER rootfs dd (dd overwrites userdata UUID)
ROOT_UUID=$(blkid /dev/block/bootdevice/by-name/userdata | grep -o 'UUID="[^"]*"' | cut -d'"' -f2)
if [ -n "$BOOT_UUID" ] && [ -n "$ROOT_UUID" ]; then
  sed -i "s/pmos_boot_uuid=[^ ]*/pmos_boot_uuid=$BOOT_UUID/g" /tmp/pmos_boot_mnt/extlinux/extlinux.conf
  sed -i "s/pmos_root_uuid=[^ ]*/pmos_root_uuid=$ROOT_UUID/g" /tmp/pmos_boot_mnt/extlinux/extlinux.conf
  ui_print "- extlinux UUIDs updated:"
  ui_print "  -> Boot UUID: $BOOT_UUID"
  ui_print "  -> Root UUID: $ROOT_UUID"
else
  ui_print "! Warning: gagal deteksi UUID. Cek extlinux.conf."
fi

sync
umount /tmp/pmos_boot_mnt 2>/dev/null
rm -rf /tmp/pmos_install /tmp/pmos_boot_mnt

ui_print ""
ui_print "========================================"
ui_print " Selesai! Reboot ke system.            "
ui_print " Login: user / 147147                  "
ui_print "========================================"
UB
chmod +x "$STAGE/META-INF/com/google/android/update-binary"

(cd "$STAGE" && zip -r9 "$OUT/pmos-oppo-a37f-tty-installer.zip" META-INF lk2nd.img pmos_boot)

(cd "$OUT" && sha256sum pmos-oppo-a37f-tty-installer.zip oppo-a37f-root.img vmlinuz initramfs msm8916-oppo-a37.dtb > SHA256SUMS)
echo "Done. Artifacts in $OUT:"
ls -lh "$OUT"
echo "Flash: TWRP backup first (copy it OUT of internal storage), then follow"
echo "the v1.2 release instructions, replacing vmlinuz/dtb with these:"
echo "  format userdata ext4 -> dd oppo-a37f-root.img to userdata ->"
echo "  twrp install pmos-oppo-a37f-tty-installer.zip -> reboot"
echo "First login (TTY console): user / $PMOS_PASSWORD"
