#!/sbin/sh
# Recovery zip: finish the rootfs install using the AIO zip already on OTG
# (reads rootfs/partNN chunks from pmos-oppo-a37f-sxmo-flash.zip).
# Does NOT touch lk2nd/pmOS_boot (already installed by the AIO run).
# Fix: TWRP's busybox dd is built without conv= support ("conv option
# disabled"), so plain dd is used, and /data is unmounted before raw writes.
OUTFD=$2
ZIPFILE=$3
ui_print() { echo -e "ui_print $1\nui_print" > /proc/self/fd/$OUTFD; }

CHUNK_MB=64
N_CHUNKS=28

BOOT_DEV=${BOOT_DEV:-/dev/block/bootdevice/by-name/system}
ROOT_DEV=${ROOT_DEV:-/dev/block/bootdevice/by-name/userdata}
TMP=/tmp/pmos_rootfs_repair
BIGNAME=pmos-oppo-a37f-sxmo-flash.zip

UNZIP="unzip"
command -v unzip >/dev/null 2>&1 || UNZIP="busybox unzip"

die() { ui_print "! $1"; ui_print "  Berhenti. Tidak ada reboot otomatis."; exit 1; }

uuid_raw() {
  HEX=$(dd if="$1" bs=1 skip=$((1024+0x68)) count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')
  if [ "${#HEX}" -eq 32 ]; then
    echo "$HEX" | sed 's/\(........\)\(....\)\(....\)\(....\)\(............\)/\1-\2-\3-\4-\5/'
  fi
}

ui_print "========================================"
ui_print "  OPPO A37f pmOS SXMO - tulis rootfs     "
ui_print "  (pakai zip AIO yang ada di OTG)        "
ui_print "========================================"

# --- Locate the big AIO zip ONLY on external storage (OTG/SD), never on
#     internal storage: we overwrite userdata raw while reading it. ---
BIG=""
for d in /usb-otg/pmos-tty /usb-otg /usb_otg/pmos-tty /usb_otg \
         /external_sd/pmos-tty /external_sd /sdcard1/pmos-tty /sdcard1; do
  if [ -f "$d/$BIGNAME" ]; then BIG="$d/$BIGNAME"; break; fi
done
if [ -z "$BIG" ]; then
  # Same folder as this small zip, only if that folder is external storage.
  ZDIR=$(dirname "$ZIPFILE" 2>/dev/null)
  case "$ZDIR" in
    /usb-otg*|/usb_otg*|/external_sd*|/sdcard1*)
      [ -f "$ZDIR/$BIGNAME" ] && BIG="$ZDIR/$BIGNAME" ;;
  esac
fi
if [ -z "$BIG" ]; then
  ui_print "! $BIGNAME tidak ditemukan di OTG/SD."
  ui_print "  Taruh di /usb-otg/pmos-tty/ (folder yang sama dengan"
  ui_print "  zip yang tadi di-flash), lalu flash ulang zip ini."
  exit 1
fi
ui_print "- Sumber rootfs: $BIG"

# --- /data must not be mounted while writing raw to userdata ---
ui_print "- Unmount /data sebelum tulis userdata..."
umount /data 2>/dev/null
umount /data 2>/dev/null
umount -l /data 2>/dev/null
umount "$ROOT_DEV" 2>/dev/null
if grep -q " /data " /proc/mounts 2>/dev/null; then
  ui_print "! /data masih ter-mount."
  ui_print "  Di TWRP: Mount -> hilangkan centang Data (atau reboot ke"
  ui_print "  TWRP lagi), lalu flash ulang zip ini."
  exit 1
fi

# --- Write rootfs chunks ---
# Also clear leftovers from the earlier failed AIO attempt (it died leaving
# a 64 MiB part in /tmp, which is small tmpfs).
rm -rf /tmp/pmos_aio "$TMP"
mkdir -p "$TMP/rootfs"
ui_print "- Tulis rootfs ke userdata ($N_CHUNKS x ${CHUNK_MB}MB)"
# >>> ROOTFS-LOOP
i=0
while [ "$i" -lt "$N_CHUNKS" ]; do
  NN=$(printf '%03d' "$i")
  PART="$TMP/rootfs/part$NN"
  rm -f "$PART"
  $UNZIP -o -d "$TMP" "$BIG" "rootfs/part$NN" >/dev/null 2>&1
  [ -s "$PART" ] || die "Gagal extract rootfs/part$NN dari zip AIO ($BIG)."
  SZ=$(wc -c < "$PART" | tr -d ' ')
  ui_print "  -> part$NN: $SZ bytes @ $((i*CHUNK_MB))MB"
  # TWRP busybox dd has no conv= support: plain dd on block device.
  ERR=$(dd if="$PART" of="$ROOT_DEV" bs=1048576 seek=$((i*CHUNK_MB)) 2>&1) \
    || die "dd gagal di part$NN: $ERR"
  rm -f "$PART"
  i=$((i+1))
done
# <<< ROOTFS-LOOP
sync
rm -rf "$TMP"
ui_print "  -> rootfs selesai ditulis"

# --- Fix extlinux UUIDs (boot + root) ---
ui_print "- Fix UUID di extlinux.conf..."
BOOT_UUID=$(uuid_raw "$BOOT_DEV")
ROOT_UUID=$(uuid_raw "$ROOT_DEV")
ui_print "  -> Boot UUID: ${BOOT_UUID:-GAGAL}"
ui_print "  -> Root UUID: ${ROOT_UUID:-GAGAL}"
if [ -z "$BOOT_UUID" ] || [ -z "$ROOT_UUID" ]; then
  ui_print "! UUID gagal dibaca. Setelah ini flash pmos-oppo-a37f-fix-uuid.zip"
  ui_print "  sebelum reboot."
  exit 1
fi

MNT=/tmp/pmos_boot_mnt
mkdir -p "$MNT"
umount "$MNT" 2>/dev/null
mount -t ext2 "$BOOT_DEV" "$MNT" 2>/dev/null \
  || mount "$BOOT_DEV" "$MNT" 2>/dev/null \
  || die "Gagal mount pmOS_boot untuk fix extlinux.conf."
if [ ! -f "$MNT/extlinux/extlinux.conf" ]; then
  umount "$MNT" 2>/dev/null
  die "extlinux.conf tidak ada di pmOS_boot. Flash ulang pmos-oppo-a37f-sxmo-flash.zip."
fi
sed -i "s/pmos_boot_uuid=[^ ]*/pmos_boot_uuid=$BOOT_UUID/g" "$MNT/extlinux/extlinux.conf"
sed -i "s/pmos_root_uuid=[^ ]*/pmos_root_uuid=$ROOT_UUID/g" "$MNT/extlinux/extlinux.conf"
sync
if grep -q "pmos_root_uuid=$ROOT_UUID" "$MNT/extlinux/extlinux.conf" &&
   grep -q "pmos_boot_uuid=$BOOT_UUID" "$MNT/extlinux/extlinux.conf"; then
  ui_print "  -> extlinux.conf sudah diperbarui"
else
  umount "$MNT" 2>/dev/null
  die "Verifikasi extlinux.conf gagal."
fi
umount "$MNT" 2>/dev/null
sync

ui_print ""
ui_print "========================================"
ui_print " Selesai. TIDAK reboot otomatis.       "
ui_print " Sekarang Reboot -> System.            "
ui_print " Login: user / 147147                  "
ui_print " Keyboard: Volume Down / swipe bawah   "
ui_print "========================================"
ui_print "TWRP 'Failed to mount /data' = normal."
exit 0
