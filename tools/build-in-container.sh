#!/bin/bash
# Runs inside a rust:1-bookworm container (from build-helper.sh or the build
# workflow). Writes the results to helper/out/.
# Set TEST_ONLY=1 to run the tests and collect the licences without building for
# the tablet.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$REPO/helper/target}
TARGET=armv7-unknown-linux-gnueabihf
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_GNUEABIHF_LINKER=arm-linux-gnueabihf-gcc
export CC_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-gcc
mkdir -p "$REPO/helper/out"
cd "$REPO/helper"

echo "== tests"
cargo test --release --locked 2>&1 | grep -E "^(test result|error|warning: unused|failures)" || {
    echo "tests failed; run 'cargo test' in helper/ for details" >&2
    exit 1
}

echo "== licences of the libraries"
python3 "$REPO/tools/third_party_notices.py" "$REPO/helper/out/THIRD-PARTY-LICENSES.txt"

[ -z "${TEST_ONLY:-}" ] || exit 0

echo "== compiler for the tablet"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends gcc-arm-linux-gnueabihf libc6-dev-armhf-cross >/dev/null
rustup target add "$TARGET" >/dev/null

echo "== build"
cargo build --release --locked --target "$TARGET"
cp "$CARGO_TARGET_DIR/$TARGET/release/aihelper" "$REPO/helper/out/"
echo "highest glibc symbol: $(arm-linux-gnueabihf-objdump -T "$REPO/helper/out/aihelper" | grep -o "GLIBC_[0-9.]*" | sort -uV | tail -n 1)"
cd "$REPO/helper/out" && sha256sum aihelper
