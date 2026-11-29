#!/usr/bin/env bash
set -euo pipefail

# Build Linux 7.3.4 FIT kernel and MT7916 Wi-Fi 6 modules for Skyworth SK-D847N
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/build}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/out}"
KVER="7.3.4"
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$WORK_DIR" "$OUT_DIR"

echo "=== 1. Fetch upstream zx279133-ponwrt-build and Linux $KVER ==="
if [ ! -d "$WORK_DIR/ponwrt-build" ]; then
	git clone --depth=1 https://github.com/woodnaonly/zx279133-ponwrt-build.git "$WORK_DIR/ponwrt-build"
fi

if [ ! -f "$WORK_DIR/linux-${KVER}.tar.xz" ]; then
	curl -fL "https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-${KVER}.tar.xz" \
		-o "$WORK_DIR/linux-${KVER}.tar.xz"
fi

KSRC="$WORK_DIR/linux-${KVER}"
rm -rf "$KSRC"
tar -xf "$WORK_DIR/linux-${KVER}.tar.xz" -C "$WORK_DIR"

echo "=== 2. Apply ZX279133 base patches + SK-D847N PCIe & DTS ==="
for p in "$WORK_DIR/ponwrt-build/kernel-patches/7.3"/*.patch \
         "$WORK_DIR/ponwrt-build/kernel-patches/7.3-local"/*.patch; do
	[ -f "$p" ] || continue
	echo "Applying $(basename "$p")"
	patch -d "$KSRC" -p1 -N --batch < "$p"
done

# Apply SK-D840N base DTS overlay if present
if [ -f "$WORK_DIR/ponwrt-build/scripts/apply-sk-overlay-73.sh" ]; then
	bash "$WORK_DIR/ponwrt-build/scripts/apply-sk-overlay-73.sh" "$KSRC" || true
fi

# Apply SK-D847N PCIe pinctrl & DWC host driver patches
patch -d "$KSRC" -p1 -N --batch < "$ROOT_DIR/kernel/patches/0001-pinctrl-zx279133-add-pcie0-pcie1-mux.patch"
patch -d "$KSRC" -p1 -N --batch < "$ROOT_DIR/kernel/patches/0002-pci-dwc-hook-zx279133-pcie.patch"
cp "$ROOT_DIR/kernel/drivers/pcie-zx279133.c" "$KSRC/drivers/pci/controller/dwc/pcie-zx279133.c"
cp "$ROOT_DIR/kernel/dts/zx279133-sk-d847n-flash.dts" "$KSRC/arch/arm64/boot/dts/zte/zx279133-sk-d847n-flash.dts"
if ! grep -q "zx279133-sk-d847n-flash.dtb" "$KSRC/arch/arm64/boot/dts/zte/Makefile"; then
	echo "dtb-y += zx279133-sk-d847n-flash.dtb" >> "$KSRC/arch/arm64/boot/dts/zte/Makefile"
fi

echo "=== 3. Fetch built-in firmware blobs (mcode, regulatory.db, MT7916) ==="
mkdir -p "$KSRC/firmware/zte/zx279133" "$KSRC/firmware/mediatek"

# NPPT microcode from ponwrt-build / cnjn
MCODE_SRC="$(find "$WORK_DIR/ponwrt-build" -name 'mcode_intel.bin' | head -n1 || true)"
if [ -n "$MCODE_SRC" ]; then
	cp "$MCODE_SRC" "$KSRC/firmware/zte/zx279133/mcode_intel.bin"
else
	curl -fL "https://raw.githubusercontent.com/cnjn/immortalwrt/sr1010-zx279133/target/linux/zte/files/firmware/zte/zx279133/mcode_intel.bin" \
		-o "$KSRC/firmware/zte/zx279133/mcode_intel.bin"
fi

# Unsigned regulatory.db + MT7916 firmware from kernel.org
curl -fL "https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/plain/regulatory.db" \
	-o "$KSRC/firmware/regulatory.db"
for fw in mt7916_wa.bin mt7916_wm.bin mt7916_rom_patch.bin; do
	curl -fL "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/mediatek/${fw}" \
		-o "$KSRC/firmware/mediatek/${fw}"
done

echo "=== 4. Compile Linux $KVER Image.gz, DTB, and modules ==="
cp "$ROOT_DIR/config/kernel-7.3.4.defconfig" "$KSRC/.config"
make -C "$KSRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
make -C "$KSRC" -j"$JOBS" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
	Image.gz zte/zx279133-sk-d847n-flash.dtb modules

echo "=== 5. Package FIT image and stripped mt7915e modules ==="
cp "$KSRC/arch/arm64/boot/Image.gz" "$WORK_DIR/Image.gz"
cp "$KSRC/arch/arm64/boot/dts/zte/zx279133-sk-d847n-flash.dtb" "$WORK_DIR/zx279133-sk-d847n-flash.dtb"
sed -e "s|src/linux-7.3.4/arch/arm64/boot/Image.gz|$WORK_DIR/Image.gz|g" \
    -e "s|src/linux-7.3.4/arch/arm64/boot/dts/zte/zx279133-sk-d847n-flash.dtb|$WORK_DIR/zx279133-sk-d847n-flash.dtb|g" \
    "$ROOT_DIR/config/sk-d847n-flash.its" > "$WORK_DIR/sk-d847n-flash.its"

mkimage -f "$WORK_DIR/sk-d847n-flash.its" "$OUT_DIR/sk-d847n-kernel.itb"

mkdir -p "$OUT_DIR/modules"
cp "$KSRC/drivers/net/wireless/mediatek/mt76/mt76.ko" \
   "$KSRC/drivers/net/wireless/mediatek/mt76/mt76-connac-lib.ko" \
   "$KSRC/drivers/net/wireless/mediatek/mt76/mt7915/mt7915e.ko" \
   "$OUT_DIR/modules/"
aarch64-linux-gnu-strip --strip-unneeded "$OUT_DIR/modules/"*.ko
tar -czf "$OUT_DIR/sk-d847n-mt7915e-modules-${KVER}.tar.gz" -C "$OUT_DIR/modules" .

(cd "$OUT_DIR" && sha256sum sk-d847n-kernel.itb "sk-d847n-mt7915e-modules-${KVER}.tar.gz" > SHA256SUMS.kernel)
echo "=== Build complete ==="
ls -lh "$OUT_DIR"
