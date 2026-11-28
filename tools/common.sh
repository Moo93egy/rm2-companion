# Shared by the PC scripts. Source it; do not run it.
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export MSYS_NO_PATHCONV=1
IMAGE_RUST=${IMAGE_RUST:-rust:1-bookworm}
QMLDIFF_VOLUME=${QMLDIFF_VOLUME:-rm2c-qmldiff}
QMLDIFF_REV=fceacdd79e5cda2333a8a408bbde49901786aea5

# A path Docker understands, also under Git Bash on Windows
hostpath() {
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -am "$1"
    else
        echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
    fi
}

# The supported software versions, one per line
versions() { sed 's/#.*//; s/[[:space:]]//g' "$REPO/versions.txt" | grep -v '^$'; }

# in_qmldiff 'shell commands using $Q' [docker run options...]
# qmldiff is built from its pinned source the first time, which downloads it.
in_qmldiff() {
    local script=$1
    shift
    docker run --rm "$@" -v "$QMLDIFF_VOLUME:/target" "$IMAGE_RUST" bash -euc '
        Q=""
        for q in /target/bin/qmldiff /target/release/qmldiff; do
            if [ -x "$q" ]; then Q=$q; break; fi
        done
        if [ -z "$Q" ]; then
            echo "building qmldiff (first run only)" >&2
            cargo install --quiet --git https://github.com/asivery/qmldiff --rev '"$QMLDIFF_REV"' --root /target
            Q=/target/bin/qmldiff
        fi
        '"$script"
}
