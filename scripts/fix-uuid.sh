#!/sbin/sh
# Fix pmos_boot_uuid / pmos_root_uuid in extlinux.conf (OPPO A37f pmOS).
#
# Safe repair zip: it only rewrites extlinux.conf on the pmOS_boot (system)
# partition; nothing else is touched.
#
# UUIDs are read straight from the ext4 superblock (offset 1024 + 0x68)
# instead of blkid/tune2fs, because the e2fsprogs shipped with older TWRP
# cannot read images using orphan_file/metadata_csum_seed/64bit.
OUTFD=$2
ZIPFILE=$3
ui_print() { echo -e "ui_print $1\nui_print" > /proc/self/fd/$OUTFD; }

BOOT_DEV=${BOOT_DEV:-/dev/block/bootdevice/by-name/system}
ROOT_DEV=${ROOT_DEV:-/dev/block/bootdevice/by-name/userdata}
MNT=/tmp/pmos_boot_uuid

uuid_raw() {
  HEX=$(dd if="$1" bs=1 skip=$((1024+0x68)) count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')
  if [ "${#HEX}" -eq 32 ]; then
    echo "$HEX" | sed 's/\(........\)\(....\)\(....\)\(....\)\(............\)/\1-\2-\3-\4-\5/'
  fi
}

uuid_any() {
  U=$(uuid_raw "$1")
  if [ -z "$U" ]; then
    U=$(blkid "$1" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')
  fi
  echo "$U"
}

ui_print "========================================"
ui_print "  Fix UUID extlinux.conf                "
ui_print "========================================"

BOOT_UUID=$(uuid_any "$BOOT_DEV")
ROOT_UUID=$(uuid_any "$ROOT_DEV")
ui_print "- Boot UUID: ${BOOT_UUID:-TIDAK TERBACA}"
ui_print "- Root UUID: ${ROOT_UUID:-TIDAK TERBACA}"

if [ -z "$BOOT_UUID" ] || [ -z "$ROOT_UUID" ]; then
  ui_print "! Gagal baca UUID. Jangan reboot; lapor output ini."
  exit 1
fi

mkdir -p "$MNT"
umount "$MNT" 2>/dev/null
mount -t ext2 "$BOOT_DEV" "$MNT" 2>/dev/null || mount "$BOOT_DEV" "$MNT" 2>/dev/null

if [ ! -f "$MNT/extlinux/extlinux.conf" ]; then
  ui_print "! extlinux.conf tidak ada di pmOS_boot."
  ui_print "  Boot lk2nd + pmOS_boot belum terpasang; flash zip AIO."
  umount "$MNT" 2>/dev/null
  exit 1
fi

ui_print "- extlinux.conf sebelum:"
grep "pmos_root_uuid" "$MNT/extlinux/extlinux.conf" | while read -r l; do
  ui_print "  $l"
done

sed -i "s/pmos_boot_uuid=[^ ]*/pmos_boot_uuid=$BOOT_UUID/g" "$MNT/extlinux/extlinux.conf"
sed -i "s/pmos_root_uuid=[^ ]*/pmos_root_uuid=$ROOT_UUID/g" "$MNT/extlinux/extlinux.conf"
sync

ui_print "- extlinux.conf sesudah:"
grep "pmos_root_uuid" "$MNT/extlinux/extlinux.conf" | while read -r l; do
  ui_print "  $l"
done

# Verify the replacement actually landed.
if grep -q "pmos_root_uuid=$ROOT_UUID" "$MNT/extlinux/extlinux.conf" &&
   grep -q "pmos_boot_uuid=$BOOT_UUID" "$MNT/extlinux/extlinux.conf"; then
  ui_print "  -> OK, UUID cocok."
else
  ui_print "! Penulisan UUID gagal diverifikasi. Jangan reboot."
  umount "$MNT" 2>/dev/null
  exit 1
fi

umount "$MNT" 2>/dev/null
ui_print ""
ui_print "- Selesai. Sekarang boleh REBOOT."
ui_print "========================================"
exit 0
