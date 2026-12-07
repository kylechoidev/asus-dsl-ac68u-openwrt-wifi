#!/usr/bin/env bash
set -euo pipefail

# Reproducible build script for ASUS DSL-AC68U (RT-AC68U profile)
# Builds OpenWrt main + PR #26717 (kmod-b43-next, Linux 6.18.x)

BUILD_DIR="${BUILD_DIR:-$PWD/openwrt-b43-next}"
PR_NUM="${PR_NUM:-26717}"
JOBS="${JOBS:-$(nproc)}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

if [ ! -d .git ]; then
  git init
  git remote add origin https://github.com/openwrt/openwrt.git
fi

echo "=== Fetching OpenWrt PR #${PR_NUM} ==="
git fetch --depth 100 origin "pull/${PR_NUM}/head:b43-next-pr"
git checkout -f b43-next-pr
git log -n 5 --oneline

echo "=== Updating and installing feeds ==="
./scripts/feeds update -a
./scripts/feeds install -a

echo "=== Applying config.seed ==="
cp "$SCRIPT_DIR/config.seed" .config
make defconfig

echo "=== Downloading sources ==="
make download -j"$JOBS"

echo "=== Compiling OpenWrt image (-j${JOBS}) ==="
make -j"$JOBS" V=s 2>&1 | tee build.log

echo "=== Build complete ==="
ls -lh bin/targets/bcm53xx/generic/*rt-ac68u*
sha256sum bin/targets/bcm53xx/generic/*rt-ac68u*.trx
