#!/bin/bash
# Runs on the tablet. The easy installer on your computer sends it there.
#
# Usage: setup.sh install | start | uninstall [purge]
#
# "install" needs rm2-companion.tar.gz and xovi-arm32.tar.gz next to it, and
# "uninstall" needs uninstall.sh.
# The tablet has BusyBox tools: use only their options here.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
HOME_DIR=${HOME_DIR:-/home/root}
XOVI=${XOVI:-$HOME_DIR/xovi}
APP=${APP:-$HOME_DIR/ai}
OS_RELEASE=${OS_RELEASE:-/etc/os-release}
MACHINE_FILE=${MACHINE_FILE:-/sys/devices/soc0/machine}
REBUILD_LIMIT=${REBUILD_LIMIT:-300} # seconds allowed for XOVI's preparation
HELPER_WAIT=${HELPER_WAIT:-20}
QRR="$XOVI/exthome/qt-resource-rebuilder"
BUILT_FOR="$APP/package/hashtab-version" # software the lookup table was made on

# Set while the interface may be stopped or half started
interface_at_risk=""

say() { printf '\n== %s\n' "$*"; }
stop() {
    printf '\nSTOPPED: %s\n' "$*" >&2
    exit 1
}

# Never leave the tablet without its interface
restore_interface() {
    [ -n "$interface_at_risk" ] || return 0
    echo "Bringing back the standard interface." >&2
    local pid
    "$XOVI/stock" >/dev/null 2>&1 || true
    if ! systemctl is-active --quiet xochitl; then
        for pid in $(pidof xochitl || true); do kill "$pid" 2>/dev/null || true; done
        systemctl start xochitl || echo "Restart the tablet with its power button." >&2
    fi
}
trap restore_interface EXIT

check_model() {
    [ "$(cat "$MACHINE_FILE" 2>/dev/null)" = "reMarkable 2.0" ] ||
        stop "this is for the reMarkable 2 only. Nothing was changed."
}

os_version() { sed -n 's/^IMG_VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$OS_RELEASE"; }

# listed VERSION_LIST VERSION
listed() {
    [ -n "$2" ] && [ -r "$1" ] && sed 's/#.*//; s/[[:space:]]//g' "$1" | grep -x -F -- "$2" >/dev/null
}

build_table() {
    say "Preparing XOVI. This takes a minute or two."
    echo "The tablet's screen restarts. If it asks for your passcode, enter it on the tablet."
    interface_at_risk=yes
    if ! echo | timeout "$REBUILD_LIMIT" bash "$XOVI/rebuild_hashtable" >"$HERE/rebuild.log" 2>&1 ||
        [ ! -s "$QRR/hashtab" ]; then
        stop "XOVI's preparation did not finish. Run Install again, and enter your passcode on the tablet if it asks."
    fi
}

start_xovi() {
    say "Restarting the tablet's interface"
    interface_at_risk=yes
    if ! "$XOVI/start" >"$HERE/start.log" 2>&1; then
        tail -n 5 "$HERE/start.log" >&2
        stop "XOVI did not start."
    fi
    interface_at_risk=""
    local waited=0
    until systemctl is-active --quiet ai-helper; do
        [ "$waited" -lt "$HELPER_WAIT" ] ||
            stop "the interface restarted, but the helper did not start. Restart the tablet, then use Start."
        sleep 1
        waited=$((waited + 1))
    done
}

do_install() {
    check_model
    cd "$HERE"
    tar -xzf rm2-companion.tar.gz
    local version file
    version=$(os_version)
    listed rm2-companion/versions.txt "$version" ||
        stop "your tablet's software is '$version'. This release works only with: $(echo $(sed 's/#.*//' rm2-companion/versions.txt)). Nothing was changed."

    if [ -e "$XOVI" ]; then
        say "XOVI is already installed: keeping it"
    else
        say "Installing XOVI"
        # Noted first, so that Uninstall can take it out again
        mkdir -p "$APP/package"
        : >"$APP/package/xovi-added"
        tar -xzf xovi-arm32.tar.gz -C "$HOME_DIR"
    fi
    for file in start stock rebuild_hashtable extensions.d/qt-resource-rebuilder.so; do
        [ -e "$XOVI/$file" ] || stop "XOVI in $XOVI is incomplete: $file is missing. See the README."
    done

    # A table made on other software would make the mods fail
    if [ ! -s "$QRR/hashtab" ] || [ "$(cat "$BUILT_FOR" 2>/dev/null)" != "$version" ]; then
        build_table
    fi

    say "Installing rm2-companion"
    if ! bash rm2-companion/install.sh >"$HERE/install.log" 2>&1; then
        cat "$HERE/install.log" >&2
        stop "the installation did not finish."
    fi
    echo "$version" >"$BUILT_FOR"

    start_xovi
    say "Done"
    echo "On the tablet, open Settings > AI Chat to enter your API key and city."
    echo "After the tablet has been restarted or switched off, use Start to bring the additions back."
}

do_start() {
    check_model
    [ -x "$XOVI/start" ] && [ -x "$APP/aihelper" ] || stop "rm2-companion is not installed. Use Install first."
    local version
    version=$(os_version)
    listed "$APP/package/versions.txt" "$version" ||
        stop "your tablet's software is now '$version', which this release does not support. Wait for a new release."
    if [ ! -s "$QRR/hashtab" ] || { [ -f "$BUILT_FOR" ] && [ "$(cat "$BUILT_FOR")" != "$version" ]; }; then
        stop "the software changed since the installation. Use Install again."
    fi
    start_xovi
    say "Done. The additions are running."
}

# Works after a failed or half-finished installation too
do_uninstall() {
    check_model
    say "Undoing the installation"
    local option=""
    [ "${1:-}" != "purge" ] || option="--purge"
    bash "$HERE/uninstall.sh" $option || stop "some steps did not work: see above. Restart the tablet."
    say "Done"
}

case "${1:-}" in
install) do_install ;;
start) do_start ;;
uninstall) do_uninstall "${2:-}" ;;
*)
    echo "usage: $0 install | start | uninstall [purge]" >&2
    exit 2
    ;;
esac
