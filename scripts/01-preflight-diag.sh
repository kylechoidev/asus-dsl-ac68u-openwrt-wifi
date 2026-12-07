#!/usr/bin/env bash
set -euo pipefail

# Read-only hardware/NVRAM compatibility check + CFE/NVRAM flash backup
# Run against a DSL-AC68U already running OpenWrt before flashing Linux 6.18 + b43-next.

ROUTER_IP="${ROUTER_IP:-192.168.1.1}"
BACKUP_DIR="${BACKUP_DIR:-./dsl-ac68u-backup}"

mkdir -p "$BACKUP_DIR"

echo "=== Running hardware & NVRAM diagnostics on root@${ROUTER_IP} ==="
ssh "root@${ROUTER_IP}" '
echo "--- 1. SYSTEM & MTD ---"
uname -a
cat /etc/openwrt_release
cat /sys/firmware/devicetree/base/model; echo
cat /proc/mtd

echo "--- 2. PCIE DEVICES (expect 0x14e4:0x4360 or 0x14e4:0x43a0) ---"
for d in /sys/bus/pci/devices/*; do
  [ -e "$d/vendor" ] || continue
  drv=$(basename "$(readlink "$d/driver" 2>/dev/null)" 2>/dev/null || echo "unbound")
  printf "%s  vid:did=%s:%s  sub=%s:%s  class=%s  driver=%s\n" \
    "$(basename "$d")" "$(cat "$d/vendor")" "$(cat "$d/device")" \
    "$(cat "$d/subsystem_vendor")" "$(cat "$d/subsystem_device")" \
    "$(cat "$d/class")" "$drv"
done

echo "--- 3. BCMA 802.11 CORES (expect id=0x812 rev=0x2A [42]) ---"
for c in /sys/bus/bcma/devices/*; do
  [ -e "$c/id" ] || continue
  printf "%s  manuf=%s  id=%s  rev=%s  class=%s\n" \
    "$(basename "$c")" "$(cat "$c/manuf")" "$(cat "$c/id")" \
    "$(cat "$c/rev")" "$(cat "$c/class")"
done

echo "--- 4. NVRAM CALIBRATION SUMMARY (expect sromrev=11, femctrl=3, pa2ga/pa5ga) ---"
if command -v nvram >/dev/null 2>&1; then
  NVRAM_CMD="nvram show"
else
  NVRAM_MTD=$(awk -F: "/\"nvram\"/{print \"/dev/\"\$1}" /proc/mtd)
  NVRAM_CMD="strings ${NVRAM_MTD:-/dev/mtd1}"
fi
$NVRAM_CMD 2>/dev/null | grep -E \
  "(^boardtype=|^boardrev=|^boardflags|^model=|^productid=|^clkfreq=|^devpath[0-9]=|sromrev=|femctrl=|pa2ga|pa5ga|maxp2ga|maxp5ga|ccode=|regrev=|devid=|venid=)" \
  | sort -u
' | tee "$BACKUP_DIR/hardware-diag.txt"

echo "=== Backing up mtd0 (CFE bootloader), mtd1 (NVRAM), and OpenWrt config ==="
ssh "root@${ROUTER_IP}" '
sysupgrade -b /tmp/openwrt-config-backup.tar.gz
dd if=/dev/mtd0 of=/tmp/mtd0-cfe.bin bs=65536 2>/dev/null
dd if=/dev/mtd1 of=/tmp/mtd1-nvram.bin bs=65536 2>/dev/null
'
scp -O "root@${ROUTER_IP}:/tmp/openwrt-config-backup.tar.gz" \
       "root@${ROUTER_IP}:/tmp/mtd0-cfe.bin" \
       "root@${ROUTER_IP}:/tmp/mtd1-nvram.bin" \
       "$BACKUP_DIR/"
ssh "root@${ROUTER_IP}" "rm -f /tmp/openwrt-config-backup.tar.gz /tmp/mtd0-cfe.bin /tmp/mtd1-nvram.bin"

chmod 600 "$BACKUP_DIR"/*
echo "Backups saved to $BACKUP_DIR (keep mtd0-cfe.bin & mtd1-nvram.bin private!)."
