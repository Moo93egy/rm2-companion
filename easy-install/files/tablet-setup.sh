#!/bin/bash
# Runs on the tablet. The easy installer on your computer sends it there.
#
# Usage: setup.sh install [force] | start | uninstall [purge]
#
# "install" needs rm2-companion.tar.gz and xovi-arm32.tar.gz next to it, and
# "uninstall" needs uninstall.sh. A file "ai-key" next to it (the service on the
# first line, the key on the second) is saved for the AI Chat and then deleted.
# "force" installs on untested software. Exit status 3 means the software is
# untested and "force" was not given.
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
FORCE_WATCH=${FORCE_WATCH:-60} # seconds the interface is watched on untested software
QRR="$XOVI/exthome/qt-resource-rebuilder"
BUILT_FOR="$APP/package/hashtab-version" # software the lookup table was made on

# Set while the interface may be stopped or half started
interface_at_risk=""

say() { printf '\n== %s\n' "$*"; }
stop() {
    printf '\nSTOPPED: %s\n' "$*" >&2
    exit 1
}

# Never leave the tablet without its interface, or the key behind
restore_interface() {
    rm -f "$HERE/ai-key"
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

# Whether XOVI reported that an addition could not be applied since a moment
mods_failed() {
    journalctl -u xochitl --no-pager -o cat --since "$1" 2>/dev/null |
        grep -i qmldiff | grep -iE "error|fail|panic" >/dev/null
}

# On untested software, take the additions out again if the interface suffers
watch_untested() {
    say "Watching the interface for a minute, because this software is untested"
    local restarts waited=0 trouble=""
    restarts=$(systemctl show xochitl -p NRestarts --value 2>/dev/null)
    while [ "$waited" -lt "$FORCE_WATCH" ] && [ -z "$trouble" ]; do
        sleep 5
        waited=$((waited + 5))
        if ! systemctl is-active --quiet xochitl ||
            [ "$(systemctl show xochitl -p NRestarts --value 2>/dev/null)" != "$restarts" ]; then
            trouble="the interface crashed"
        elif mods_failed "$1"; then
            trouble="an addition did not fit this software"
        fi
    done
    [ -z "$trouble" ] || {
        say "Taking the additions out again"
        bash "$APP/package/uninstall.sh" --keep-xovi || echo "Restart the tablet with its power button."
        stop "$trouble. The additions were removed; your settings were kept. This software version does not work with this release."
    }
    echo "No crash or loading error was seen. Check the screens yourself."
}

save_key() {
    [ -f "$HERE/ai-key" ] || return 0
    say "Saving your API key"
    local service
    service=$(sed -n 1p "$HERE/ai-key")
    if ! sed -n 2p "$HERE/ai-key" | "$APP/aihelper" set-key "$service"; then
        echo "The key was not saved. Enter it on the tablet under Settings > AI Chat."
    fi
    rm -f "$HERE/ai-key"
}

do_install() {
    check_model
    cd "$HERE"
    tar -xzf rm2-companion.tar.gz
    local version file option="" started
    version=$(os_version)
    if ! listed rm2-companion/versions.txt "$version"; then
        if [ "${1:-}" != "force" ]; then
            printf '\nYour tablet has software %s. This release was tested only with: %s.\nNothing was changed.\n' \
                "'$version'" "$(echo $(sed 's/#.*//' rm2-companion/versions.txt))" >&2
            exit 3
        fi
        option="--force-version"
    fi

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
    if ! bash rm2-companion/install.sh $option >"$HERE/install.log" 2>&1; then
        cat "$HERE/install.log" >&2
        stop "the installation did not finish."
    fi
    echo "$version" >"$BUILT_FOR"
    save_key

    started=$(date "+%Y-%m-%d %H:%M:%S")
    start_xovi
    [ -z "$option" ] || watch_untested "$started"
    say "Done"
    echo "On the tablet, open Settings > AI Chat to enter your API key and city."
    echo "After the tablet has been restarted or switched off, use Start to bring the additions back."
}

do_start() {
    check_model
    [ -x "$XOVI/start" ] && [ -x "$APP/aihelper" ] || stop "rm2-companion is not installed. Use Install first."
    local version untested="" started
    version=$(os_version)
    if ! listed "$APP/package/versions.txt" "$version"; then
        # Allowed only for the version you chose to install it on, untested
        [ "$(cat "$APP/package/forced-version" 2>/dev/null)" = "$version" ] ||
            stop "your tablet's software is now '$version', which this release does not support. Wait for a new release, or use Install to try it at your own risk."
        untested=yes
    fi
    if [ ! -s "$QRR/hashtab" ] || { [ -f "$BUILT_FOR" ] && [ "$(cat "$BUILT_FOR")" != "$version" ]; }; then
        stop "the software changed since the installation. Use Install again."
    fi
    started=$(date "+%Y-%m-%d %H:%M:%S")
    start_xovi
    [ -z "$untested" ] || watch_untested "$started"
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
install) do_install "${2:-}" ;;
start) do_start ;;
uninstall) do_uninstall "${2:-}" ;;
*)
    echo "usage: $0 install [force] | start | uninstall [purge]" >&2
    exit 2
    ;;
esac
