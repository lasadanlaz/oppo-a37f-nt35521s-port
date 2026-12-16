#!/usr/bin/env bash
# Build the msm8916-mainline 6.12.1 kernel for the OPPO A37 (15399)
# with support for the Truly NT35521S panel variant.
#
# This mirrors linux-postmarketos-qcom-msm8916/APKBUILD from
# shitodcy/postmarketos-oppo-a37f-mainline-kernel (which builds the
# BOE ILI9881C variant), with two changes:
#   1. panel-oppo-a37-truly-nt35521s.c is copied into
#      drivers/gpu/drm/panel/msm8916-generated/ and added with obj-y
#   2. The panel compatible in msm8916-oppo-a37.dts is switched from
#      "oppo,a37-boe-ili9881c" to "oppo,a37-truly-nt35521s"
#
# KBUILD_BUILD_VERSION=112 (pkgrel 111 + 1, as in the APKBUILD) plus the
# identical kernel config keep the vermagic identical to the prebuilt
# pmOS v1.2 rootfs, so the resulting vmlinuz+dtb can be paired with that
# rootfs without rebuilding modules.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${WORK:-$ROOT/work}"
OUT="${OUT:-$ROOT/out}"

KERNEL_TAG="v6.12.1-msm8916"
KERNEL_TARBALL="linux-${KERNEL_TAG}.tar.gz"
KERNEL_URL="https://codeload.github.com/msm8916-mainline/linux/tar.gz/refs/tags/${KERNEL_TAG}"
# sha512 of the tarball, taken from the APKBUILD sha512sums
KERNEL_SHA512="e46fecfdab77f26c5127ddfd057d31bdf441da7fbf233cd574b396e762ea8992af65f577c595bab6761d1d339016733eb3ab652bf3a221e8b1f6bad4aa6adef5"
KBUILD_BUILD_VERSION=112

PMOS_URL="https://github.com/shitodcy/postmarketos-oppo-a37f-mainline-kernel.git"
PMOS_DIR="$WORK/pmos-oppo-a37f"
KDIR="$WORK/linux-6.12.1-msm8916"

for tool in clang ld.lld make patch curl git zstd tar; do
	command -v "$tool" >/dev/null 2>&1 || {
		echo "error: missing build tool '$tool'" >&2
		echo "Debian/Ubuntu: sudo apt-get install -y clang lld llvm bc flex bison libssl-dev libelf-dev dwarves python3 zstd curl git patch kmod cpio" >&2
		exit 1
	}
done

mkdir -p "$WORK" "$OUT"

# --- Fetch the pmOS porting repo (only the kernel package folder) ---
if [ ! -d "$PMOS_DIR/linux-postmarketos-qcom-msm8916" ]; then
	rm -rf "$PMOS_DIR"
	git clone --depth 1 --filter=blob:none --sparse "$PMOS_URL" "$PMOS_DIR"
	git -C "$PMOS_DIR" sparse-checkout set linux-postmarketos-qcom-msm8916
fi
PMOS_PKG="$PMOS_DIR/linux-postmarketos-qcom-msm8916"

# --- Fetch the kernel tree ---
# Prefer the release tarball (sha512-verified like the APKBUILD), but
# fall back to a shallow git clone if codeload rate-limits the runner
# (HTTP 429 seen on GitHub-hosted runners).
if [ ! -d "$KDIR" ]; then
	if curl -L --fail --retry 5 --retry-all-errors --retry-delay 10 \
		-o "$WORK/$KERNEL_TARBALL" "$KERNEL_URL" \
		&& printf '%s  %s\n' "$KERNEL_SHA512" "$WORK/$KERNEL_TARBALL" | sha512sum -c -; then
		tar -xzf "$WORK/$KERNEL_TARBALL" -C "$WORK"
	else
		echo "warning: tarball download failed/unverified, falling back to git clone" >&2
		rm -f "$WORK/$KERNEL_TARBALL"
		git clone --depth 1 --branch "$KERNEL_TAG" \
			https://github.com/msm8916-mainline/linux.git "$KDIR"
	fi
fi

cd "$KDIR"

try_patch() {
	local patch_file="$1" required="$2"
	if patch --dry-run -p1 < "$patch_file" >/dev/null 2>&1; then
		patch -p1 < "$patch_file"
	else
		if [ "$required" = "required" ]; then
			echo "error: required patch $patch_file does not apply cleanly" >&2
			exit 1
		fi
		echo "warning: optional patch $patch_file does not apply cleanly, skipping" >&2
	fi
}

# Patches listed in the APKBUILD source= array, in order.
# NOTE: 0001-Add-Oppo-A37-BOE-ILI9881C-panel-and-DTS.patch in the same
# folder is an earlier duplicate of 0002 (both add the DTS) - the
# APKBUILD uses 0002, so we do the same and skip 0001-Add.
for p in \
	0001-kbuild-Add-fno-builtin-wcslen.patch \
	0002-oppo-a37-panel-driver.patch \
	0003-wcn36xx-disable-hwcrypto-bmps.patch
do
	try_patch "$PMOS_PKG/$p" required
done
# 0005 exists in the folder but is not in the APKBUILD source= list;
# apply it only if it applies cleanly on top of the above.
if [ -f "$PMOS_PKG/0005-oppo-a37-otg-and-audio.patch" ]; then
	try_patch "$PMOS_PKG/0005-oppo-a37-otg-and-audio.patch" optional
fi

# --- Mirrors the prepare() steps of the APKBUILD ---
cp "$PMOS_PKG/config-postmarketos-qcom-msm8916.aarch64" .config
cp "$PMOS_PKG/panel-oppo-a37-boe-ili9881c.c" drivers/gpu/drm/panel/msm8916-generated/
grep -qx "obj-y += panel-oppo-a37-boe-ili9881c.o" drivers/gpu/drm/panel/msm8916-generated/Makefile \
	|| echo "obj-y += panel-oppo-a37-boe-ili9881c.o" >> drivers/gpu/drm/panel/msm8916-generated/Makefile
grep -q "msm8916-oppo-a37.dtb" arch/arm64/boot/dts/qcom/Makefile \
	|| echo 'dtb-$(CONFIG_ARCH_QCOM) += msm8916-oppo-a37.dtb' >> arch/arm64/boot/dts/qcom/Makefile

# --- Truly NT35521S panel support (this port) ---
cp "$ROOT/panel-oppo-a37-truly-nt35521s.c" drivers/gpu/drm/panel/msm8916-generated/
grep -qx "obj-y += panel-oppo-a37-truly-nt35521s.o" drivers/gpu/drm/panel/msm8916-generated/Makefile \
	|| echo "obj-y += panel-oppo-a37-truly-nt35521s.o" >> drivers/gpu/drm/panel/msm8916-generated/Makefile
sed -i 's/oppo,a37-boe-ili9881c/oppo,a37-truly-nt35521s/g' \
	arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts
grep -q 'compatible = "oppo,a37-truly-nt35521s"' arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts
if grep -q 'compatible = "oppo,a37-boe-ili9881c"' arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts; then
	echo "error: DTS still references the BOE panel" >&2
	exit 1
fi

# --- WCNSS local MAC + firmware power-save off (local fix) ---
# wcn36xx probe hanya membaca MAC dari properti DT "local-mac-address".
# Tanpa itu perm_addr selalu 00:00:00:00:00:00 setiap boot: interface
# gagal di-up (EADDRNOTAVAIL), supplicant gagal init, unicast mati.
# Beri MAC permanen perangkat ini di node wcnss_wifi.
DTS="arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dts"
grep -q 'local-mac-address' "$DTS" || cat >> "$DTS" <<'EOF'

&wcnss_wifi {
	local-mac-address = [a8 1b 5a 84 82 03];
};
EOF
grep -q 'local-mac-address = \[a8 1b 5a 84 82 03\]' "$DTS" \
	|| { echo "error: gagal menambahkan local-mac-address ke DTS" >&2; exit 1; }

# Firmware power-save berdasarkan inaktivitas dimatikan di level config
# HAL (BMPS enter sudah dimatikan patch 0003; IMPS dimatikan di sini):
sed -i 's/WCN36XX_CFG_VAL(PS_DATA_INACTIVITY_TIMEOUT, 200)/WCN36XX_CFG_VAL(PS_DATA_INACTIVITY_TIMEOUT, 0)/g' \
	drivers/net/wireless/ath/wcn36xx/smd.c
sed -i 's/WCN36XX_CFG_VAL(ENABLE_DYNAMIC_WMMPS, 1)/WCN36XX_CFG_VAL(ENABLE_DYNAMIC_WMMPS, 0)/g' \
	drivers/net/wireless/ath/wcn36xx/smd.c
grep -q 'WCN36XX_CFG_VAL(PS_DATA_INACTIVITY_TIMEOUT, 0)' \
	drivers/net/wireless/ath/wcn36xx/smd.c \
	|| { echo "error: patch PS_DATA_INACTIVITY_TIMEOUT gagal" >&2; exit 1; }
sed -i 's/^\([[:space:]]*\)wcn36xx_smd_enter_imps(wcn);/\1\/\/wcn36xx_smd_enter_imps(wcn);/' \
	drivers/net/wireless/ath/wcn36xx/main.c
grep -q '//wcn36xx_smd_enter_imps(wcn);' \
	drivers/net/wireless/ath/wcn36xx/main.c \
	|| { echo "error: patch enter_imps gagal" >&2; exit 1; }

# --- Build (same flags as the APKBUILD) ---
MK=(make ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION="$KBUILD_BUILD_VERSION")
"${MK[@]}" olddefconfig
"${MK[@]}" -j"$(nproc)" Image.gz dtbs modules

STAGE="$WORK/stage"
rm -rf "$STAGE"
"${MK[@]}" modules_install INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1

cp arch/arm64/boot/Image.gz "$OUT/vmlinuz"
cp arch/arm64/boot/dts/qcom/msm8916-oppo-a37.dtb "$OUT/"
tar -I zstd -cf "$OUT/modules.tar.zst" -C "$STAGE" lib/modules
(cd "$OUT" && sha256sum vmlinuz msm8916-oppo-a37.dtb modules.tar.zst > SHA256SUMS)

echo "Done. Artifacts in $OUT:"
ls -lh "$OUT"
