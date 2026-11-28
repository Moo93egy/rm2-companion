#!/usr/bin/env bash
# Test and cross-compile the helper for the reMarkable 2 in a throwaway container.
# The first run downloads the Rust libraries and a compiler.
#
# Usage: build-helper.sh
set -euo pipefail
. "$(dirname "$0")/common.sh"
docker run --rm \
    -v "$(hostpath "$REPO"):/repo" \
    -v "${CARGO_VOLUME:-rm2c-cargo-registry}:/usr/local/cargo/registry" \
    -v "${TARGET_VOLUME:-rm2c-helper-target}:/target" \
    -e CARGO_TARGET_DIR=/target \
    -e TEST_ONLY="${TEST_ONLY:-}" \
    -e CARGO_NET_OFFLINE="${CARGO_NET_OFFLINE:-false}" \
    "$IMAGE_RUST" bash /repo/tools/build-in-container.sh
