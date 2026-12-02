#!/usr/bin/env bash
set -euo pipefail

# Build out-of-the-box UBI (SquashFS-XZ + UBIFS overlay) rootfs for Skyworth SK-D847N
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/build}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/out}"
KVER="7.3.4"

# ImmortalWrt 25.12.1 aarch64_cortex-a53 Wi-Fi 6 AP + UBI sysupgrade packages
APK_BASE_URL="https://downloads.immortalwrt.org/releases/25.12.1/packages/aarch64_cortex-a53/base"
APK_UBI_URL="https://downloads.immortalwrt.org/releases/25.12.1/targets/mediatek/filogic/packages/ubi-utils-2.3.0-r1.apk"
WIFI_APKS=(
	"libnl-tiny1-2025.12.02~40493a65-r1.apk"
	"iw-6.17-r1.apk"
	"wireless-regdb-2026.09.03-r1.apk"
	"ucode-mod-digest-2026.01.16~85922056-r2.apk"
	"ucode-mod-nl80211-2026.01.16~85922056-r2.apk"
	"ucode-mod-rtnl-2026.01.16~85922056-r2.apk"
	"hostapd-common-2025.08.26~ca266cc2-r6.apk"
	"wpad-basic-mbedtls-2025.08.26~ca266cc2-r6.apk"
	"wifi-scripts-1.0-r1.apk"
)

mkdir -p "$WORK_DIR/apks" "$WORK_DIR/empty_overlay" "$OUT_DIR"

echo "=== 1. Fetch base ImmortalWrt 25.12.1 ZX279133 rootfs (.cpio.gz) ==="
ROOTFS_URL="${BASE_ROOTFS_URL:-}"
if [ -z "$ROOTFS_URL" ]; then
	ROOTFS_URL="$(curl -fsSL "https://api.github.com/repos/woodnaonly/zx279133-ponwrt-build/releases?per_page=10" | python3 -c '
import sys, json
for rel in json.load(sys.stdin):
    for a in rel.get("assets", []):
        if a["name"] == "immortalwrt-zte-zx279133-rootfs.cpio.gz" and "73" in rel["tag_name"]:
            print(a["browser_download_url"])
            sys.exit(0)
sys.exit(1)
')"
fi
echo "Base rootfs URL: $ROOTFS_URL"
curl -fL "$ROOTFS_URL" -o "$WORK_DIR/base-rootfs.cpio.gz"

RFS="$WORK_DIR/rootfs"
rm -rf "$RFS"
mkdir -p "$RFS"
# Unpack cpio.gz without creating device nodes (mksquashfs adds /dev/console and /dev/null)
gzip -dc "$WORK_DIR/base-rootfs.cpio.gz" | (cd "$RFS" && cpio -idmu --no-absolute-filenames 2>/dev/null || true)

echo "=== 2. Fetch and install ImmortalWrt 25.12.1 Wi-Fi 6 + ubi-utils APK packages ==="
for apk in "${WIFI_APKS[@]}"; do
	if [ ! -f "$WORK_DIR/apks/$apk" ]; then
		curl -fL --retry 5 --retry-delay 2 "$APK_BASE_URL/$apk" -o "$WORK_DIR/apks/$apk"
	fi
done
if [ ! -f "$WORK_DIR/apks/ubi-utils-2.3.0-r1.apk" ]; then
	curl -fL --retry 5 --retry-delay 2 "$APK_UBI_URL" -o "$WORK_DIR/apks/ubi-utils-2.3.0-r1.apk"
fi

QEMU_BIN="$(command -v qemu-aarch64-static || command -v qemu-aarch64 || true)"
if [ -z "$QEMU_BIN" ]; then
	echo "ERROR: qemu-aarch64-static is required to install aarch64 APKv3 packages" >&2
	exit 1
fi

"$QEMU_BIN" "$RFS/lib/ld-musl-aarch64.so.1" \
	--library-path "$RFS/lib:$RFS/usr/lib" \
	"$RFS/usr/bin/apk" \
	--root "$RFS" \
	--allow-untrusted \
	--no-network \
	--no-scripts \
	add "$WORK_DIR/apks/"*.apk

echo "=== 3. Install MT7916 kernel modules and SK-D847N overlay ==="
mkdir -p "$RFS/lib/modules/$KVER" \
         "$RFS/lib/firmware/mediatek" \
         "$RFS/etc/init.d" \
         "$RFS/etc/rc.d" \
         "$RFS/etc/config" \
         "$RFS/rom" \
         "$RFS/overlay"

cp "$OUT_DIR/modules/mt76.ko" \
   "$OUT_DIR/modules/mt76-connac-lib.ko" \
   "$OUT_DIR/modules/mt7915e.ko" \
   "$RFS/lib/modules/$KVER/"

cp "$ROOT_DIR/files/etc/init.d/mt7916-eeprom" "$RFS/etc/init.d/mt7916-eeprom"
chmod +x "$RFS/etc/init.d/mt7916-eeprom"
ln -sf ../init.d/mt7916-eeprom "$RFS/etc/rc.d/S09mt7916-eeprom"

cp "$ROOT_DIR/files/etc/config/wireless" "$RFS/etc/config/wireless"
cp "$ROOT_DIR/files/lib/firmware/mediatek/mt7916_eeprom_default.bin" \
   "$RFS/lib/firmware/mediatek/mt7916_eeprom_default.bin"
mkdir -p "$RFS/lib/upgrade" "$RFS/etc/uci-defaults"
cp "$ROOT_DIR/files/lib/upgrade/platform.sh" "$RFS/lib/upgrade/platform.sh"
chmod +x "$RFS/lib/upgrade/platform.sh"
cp "$ROOT_DIR/files/etc/uci-defaults/90-sk-d847n-leds" "$RFS/etc/uci-defaults/90-sk-d847n-leds"
chmod +x "$RFS/etc/uci-defaults/90-sk-d847n-leds"

# Ensure clean per-unit first-boot state and standard UBI rootfs_data discovery
rm -f "$RFS/etc/fstools-shared-overlay" \
      "$RFS/lib/firmware/mediatek/mt7916_eeprom.bin" \
      "$RFS/etc/dropbear/dropbear_"*_host_key \
      "$RFS/init" \
      "$RFS/dev/console" \
      "$RFS/dev/null"

# Comment out nonexistent target/custom APK feeds so LuCI Software and `apk update` work cleanly
if [ -f "$RFS/etc/apk/repositories.d/distfeeds.list" ]; then
	sed -i -e '/targets\/zte\/zx279133/s/^/# /' -e '/zte_mesh/s/^/# /' \
		"$RFS/etc/apk/repositories.d/distfeeds.list"
fi

echo "=== 4. Pack SquashFS-XZ + UBIFS overlay into sk-d847n-rootfs.ubi ==="
rm -f "$WORK_DIR/rootfs.squashfs" "$WORK_DIR/rootfs_data.ubifs" "$OUT_DIR/sk-d847n-rootfs.ubi"

mksquashfs "$RFS" "$WORK_DIR/rootfs.squashfs" \
	-comp xz -b 262144 -noappend -all-root \
	-p '/dev/console c 600 0 0 5 1' \
	-p '/dev/null c 666 0 0 1 3'

mkfs.ubifs -m 2048 -e 126976 -c 760 -x lzo --squash-uids \
	-d "$WORK_DIR/empty_overlay" \
	-o "$WORK_DIR/rootfs_data.ubifs"

(cd "$WORK_DIR" && ubinize -o "$OUT_DIR/sk-d847n-rootfs.ubi" \
	-p 128KiB -m 2048 -s 2048 "$ROOT_DIR/config/ubinize.cfg")

echo "=== 5. Pack sk-d847n-sysupgrade.bin ==="
SYSUPG_DIR="$WORK_DIR/sysupgrade-skyworth_sk-d847n"
rm -rf "$SYSUPG_DIR" "$OUT_DIR/sk-d847n-sysupgrade.bin"
mkdir -p "$SYSUPG_DIR"
printf 'BOARD=skyworth_sk-d847n\n' > "$SYSUPG_DIR/CONTROL"
cp "$OUT_DIR/sk-d847n-kernel.itb" "$SYSUPG_DIR/kernel"
cp "$WORK_DIR/rootfs.squashfs" "$SYSUPG_DIR/root"
tar --sort=name --owner=0 --group=0 -cf "$OUT_DIR/sk-d847n-sysupgrade.bin" \
	-C "$WORK_DIR" sysupgrade-skyworth_sk-d847n

(cd "$OUT_DIR" && sha256sum \
	sk-d847n-kernel.itb \
	sk-d847n-rootfs.ubi \
	sk-d847n-sysupgrade.bin \
	"sk-d847n-mt7915e-modules-${KVER}.tar.gz" > SHA256SUMS)

echo "=== Rootfs UBI build complete ==="
ls -lh "$OUT_DIR"
