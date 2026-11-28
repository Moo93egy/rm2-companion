#!/bin/bash
# Start XOVI about a minute after boot, with safeguards against a restart loop.
#
# Usage: autostart.sh install | run | status | on | off | uninstall
#
# Optional and off unless you install it. XOVI's authors advise against
# starting XOVI at boot: read the README first.
#
# Safeguards, in order:
#   - an off switch
#   - one chance: an attempt is recorded before starting and cleared only after
#     the interface has run for five minutes. An unproven attempt makes the next
#     boot stay on the standard interface; two in a row switch autostart off.
#   - only on a software version listed in versions.txt, with no update waiting
#     to be confirmed
#   - waits for the screen to be quiet before restarting the interface
#   - goes back to the standard interface if it crashes during those five minutes
set -u

DIR=${DIR:-/home/root/xovi-autostart}
XOVI=${XOVI:-/home/root/xovi}
OS_RELEASE=${OS_RELEASE:-/etc/os-release}
UNIT_DIR=${UNIT_DIR:-/etc/systemd/system}
VERSIONS=${VERSIONS:-$DIR/versions.txt}
ACTIVE_WAIT=${ACTIVE_WAIT:-90}     # seconds to wait for the interface to be running
WATCH_SECONDS=${WATCH_SECONDS:-300} # how long it must stay healthy
POLL=${POLL:-10}

PENDING="$DIR/attempt-pending"
FAILURES="$DIR/failures"
OFF="$DIR/disabled"

log() { echo "xovi-autostart: $*"; }

xovi_active() { mount | grep -q "xochitl.service.d"; }
ui_state() { systemctl is-active xochitl 2>/dev/null; }
ui_crashes() { systemctl show xochitl -p NRestarts --value 2>/dev/null; }

wait_for_ui() {
    local waited=0
    while [ "$(ui_state)" != "active" ]; do
        [ "$waited" -ge "$ACTIVE_WAIT" ] && return 1
        sleep 1
        waited=$((waited + 1))
    done
}

# Restarting the interface while it is drawing can reboot software 3.28 and later,
# so wait until its threads have been idle for a moment (at most about 15 seconds).
wait_for_quiet_screen() {
    local pid last="" now quiet=0 tries=0
    pid=$(pidof xochitl) || return 0
    while [ "$tries" -lt 150 ] && [ "$quiet" -lt 5 ]; do
        # processor time used by all threads, and whether any is running
        now=$(cat /proc/"$pid"/task/*/stat 2>/dev/null | sed 's/.*) //' |
            awk '{ticks += $12 + $13; if ($1 == "R") busy = 1} END {print ticks + 0, busy + 0}')
        if [ "$now" = "$last" ] && [ "${now#* }" = "0" ]; then
            quiet=$((quiet + 1))
        else
            quiet=0
        fi
        last=$now
        tries=$((tries + 1))
        sleep 0.1
    done
}

give_up() {
    log "$1 Returning to the standard interface; this attempt counts as failed."
    "$XOVI/stock"
    exit 1
}

# Is this exact software version in the list? No list means no.
supported() {
    [ -n "$1" ] && [ -r "$VERSIONS" ] &&
        sed 's/#.*//; s/[[:space:]]//g' "$VERSIONS" | grep -x -F -- "$1" >/dev/null
}

# Copy this script, the timer and the version list into place and switch on
install_files() {
    local here list
    here=$(cd "$(dirname "$0")" && pwd)
    list="$here/../versions.txt"
    [ -r "$list" ] || { log "versions.txt not found next to the release files."; exit 1; }
    [ -x "$XOVI/start" ] || { log "XOVI is not installed."; exit 1; }
    mkdir -p "$DIR" "$UNIT_DIR"
    if [ ! "$here" -ef "$DIR" ]; then
        cp "$here/autostart.sh" "$DIR/autostart.sh"
        cp "$list" "$DIR/versions.txt"
    fi
    chmod 755 "$DIR/autostart.sh"
    cp "$here/xovi-autostart.service" "$here/xovi-autostart.timer" "$UNIT_DIR/"
    rm -f "$OFF" "$PENDING" "$FAILURES"
    systemctl daemon-reload
    systemctl enable xovi-autostart.timer
    sync
    log "installed and switched on from the next boot. Turn off with: $DIR/autostart.sh off"
}

run() {
    if [ -e "$OFF" ]; then
        log "switched off: $(cat "$OFF")"
        exit 0
    fi

    if [ -e "$PENDING" ]; then
        local count
        count=$(($(cat "$FAILURES" 2>/dev/null || echo 0) + 1))
        echo "$count" >"$FAILURES"
        rm -f "$PENDING"
        if [ "$count" -ge 2 ]; then
            echo "two automatic starts in a row were not confirmed" >"$OFF"
            log "two unconfirmed starts in a row: switched off until you run 'autostart.sh on'."
        else
            log "the last automatic start was not confirmed: staying on the standard interface this time."
        fi
        sync
        exit 0
    fi

    local version
    version=$(sed -n 's/^IMG_VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$OS_RELEASE")
    if ! supported "$version"; then
        log "software is '$version', not in the list of tested versions: not starting."
        exit 0
    fi
    if [ "$(fw_printenv -n upgrade_available 2>/dev/null)" != "0" ] ||
        [ "$(fw_printenv -n bootcount 2>/dev/null)" != "0" ]; then
        log "a software update is not confirmed yet (or the boot state is unreadable): not starting."
        exit 0
    fi
    if [ ! -x "$XOVI/start" ] || [ ! -x "$XOVI/stock" ] || [ ! -s "$XOVI/exthome/qt-resource-rebuilder/hashtab" ]; then
        log "XOVI or its lookup table is missing: not starting."
        exit 0
    fi
    if xovi_active; then
        log "XOVI is already running: nothing to do."
        exit 0
    fi
    if ! wait_for_ui; then
        log "the standard interface is not running: not starting."
        exit 0
    fi

    wait_for_quiet_screen

    # Record the attempt before doing anything that could reboot the tablet
    date >"$PENDING" || { log "cannot record the attempt: not starting."; exit 1; }
    sync

    log "starting XOVI."
    systemctl reset-failed xochitl
    "$XOVI/start" || give_up "The XOVI start script reported an error."
    wait_for_ui || give_up "The interface did not come back."

    local waited=0
    while [ "$waited" -lt "$WATCH_SECONDS" ]; do
        sleep "$POLL"
        waited=$((waited + POLL))
        if ! xovi_active; then
            # Only 'xovi/stock' or a reboot removes it, so this was on purpose
            rm -f "$PENDING"
            log "XOVI was switched off by hand: stopping the watch."
            exit 0
        fi
        [ "$(ui_crashes)" = "0" ] || give_up "The interface crashed."
        [ "$(ui_state)" != "failed" ] || give_up "The interface failed."
    done

    rm -f "$PENDING" "$FAILURES"
    sync
    log "the interface stayed healthy: start confirmed."
}

status() {
    systemctl is-enabled xovi-autostart.timer 2>/dev/null | sed 's/^/timer: /'
    if [ -e "$OFF" ]; then echo "switched off: $(cat "$OFF")"; else echo "switched on"; fi
    [ -e "$PENDING" ] && echo "an attempt is awaiting confirmation"
    echo "unconfirmed attempts in a row: $(cat "$FAILURES" 2>/dev/null || echo 0)"
    if xovi_active; then echo "XOVI: running"; else echo "XOVI: not running"; fi
    journalctl -u xovi-autostart.service --no-pager -n 5 -o cat 2>/dev/null
}

case "${1:-}" in
install) install_files ;;
run) run ;;
status) status ;;
on)
    rm -f "$OFF" "$PENDING" "$FAILURES"
    systemctl enable xovi-autostart.timer
    sync
    log "switched on from the next boot."
    ;;
off)
    echo "switched off by hand" >"$OFF"
    sync
    log "switched off."
    ;;
uninstall)
    systemctl disable xovi-autostart.timer
    systemctl stop xovi-autostart.timer xovi-autostart.service
    rm -f "$UNIT_DIR/xovi-autostart.timer" "$UNIT_DIR/xovi-autostart.service"
    systemctl daemon-reload
    rm -f "$DIR/autostart.sh" "$DIR/versions.txt" "$OFF" "$PENDING" "$FAILURES"
    rmdir "$DIR" 2>/dev/null
    log "removed. XOVI itself is unchanged."
    ;;
*)
    echo "usage: $0 install | run | status | on | off | uninstall" >&2
    exit 2
    ;;
esac
