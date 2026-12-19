#!/usr/bin/env bash
# Reproducible ZWRT (ImmortalWrt 25.12.1 + Linux 7.3.8 + 0-CPU WOE) build script for Skyworth SK-D847N
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/build/zwrt}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/out}"

ZWRT_REPO="${ZWRT_REPO:-https://github.com/fxfall/ZWRT.git}"
ZWRT_COMMIT="${ZWRT_COMMIT:-7e5ef9ddf22a8ab1bd05dc63e9b042f67e4aef3a}"
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$(dirname "$WORK_DIR")" "$OUT_DIR"

if [ ! -d "$WORK_DIR/.git" ]; then
    echo "==> Initializing ZWRT repo ($ZWRT_COMMIT)..."
    mkdir -p "$WORK_DIR"
    git -C "$WORK_DIR" init
    git -C "$WORK_DIR" remote add origin "$ZWRT_REPO"
fi

echo "==> Checking out pinned ZWRT commit $ZWRT_COMMIT..."
git -C "$WORK_DIR" fetch origin --tags
git -C "$WORK_DIR" checkout -f "$ZWRT_COMMIT"
git -C "$WORK_DIR" clean -fd -e dl -e .ccache

echo "==> Applying SK-D847N patches..."
for p in "$ROOT_DIR"/zwrt/patches/*.patch; do
    [ -f "$p" ] || continue
    echo "    applying $(basename "$p")"
    git -C "$WORK_DIR" apply "$p"
done

echo "==> Copying SK-D847N overlay files..."
cp -a "$ROOT_DIR"/zwrt/overlay/. "$WORK_DIR/"

cd "$WORK_DIR"

echo "==> Updating and installing feeds..."
./scripts/feeds update -a
./scripts/feeds install -a

echo "==> Configuring skyworth_sk-d847n..."
cp "$ROOT_DIR/zwrt/defconfig" .config
rm -rf tmp
make defconfig

echo "==> Downloading sources..."
make download -j8

echo "==> Building ZWRT firmware with $JOBS jobs..."
make -j"$JOBS" || make -j1 V=s

BIN_DIR="$WORK_DIR/bin/targets/zte/zx279133"
cp "$BIN_DIR/immortalwrt-zte-zx279133-skyworth_sk-d847n-initramfs.itb" \
   "$OUT_DIR/sk-d847n-zwrt-initramfs.itb"
cp "$BIN_DIR/immortalwrt-zte-zx279133-skyworth_sk-d847n-squashfs-sysupgrade.bin" \
   "$OUT_DIR/sk-d847n-zwrt-sysupgrade.bin"
cp "$BIN_DIR/immortalwrt-zte-zx279133-skyworth_sk-d847n.manifest" \
   "$OUT_DIR/sk-d847n-zwrt.manifest"

(
    cd "$OUT_DIR"
    sha256sum \
        sk-d847n-zwrt-initramfs.itb \
        sk-d847n-zwrt-sysupgrade.bin \
        sk-d847n-zwrt.manifest > SHA256SUMS
)

echo "==> Build complete! Outputs in $OUT_DIR:"
ls -lh "$OUT_DIR"
