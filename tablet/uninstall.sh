#!/bin/bash
# Undo rm2-companion: bring back the standard interface and remove what was added.
# Safe to run after a failed or half-finished installation, and more than once.
#
# Usage: uninstall.sh [--purge] [--keep-xovi]
#   --purge      also delete your settings, API key, calendar links, to-do list
#                and saved replies
#   --keep-xovi  keep XOVI even if the easy installer added it
#
# XOVI is removed only if the easy installer added it and nothing else uses it.
# The tablet has BusyBox tools: use only their options here.
set -u

HOME_DIR=${HOME_DIR:-/home/root}
XOVI=${XOVI:-$HOME_DIR/xovi}
APP=${APP:-$HOME_DIR/ai}
AUTOSTART_DIR=${AUTOSTART_DIR:-$HOME_DIR/xovi-autostart}
TRIPLETAP_DIR=${TRIPLETAP_DIR:-$HOME_DIR/xovi-tripletap}
UNIT_DIR=${UNIT_DIR:-/etc/systemd/system}
QRR="$XOVI/exthome/qt-resource-rebuilder"
XOVI_ADDED="$APP/package/xovi-added" # written by the easy installer

purge=""
keep_xovi=""
for option in "$@"; do
    case $option in
    --purge) purge=yes ;;
    --keep-xovi) keep_xovi=yes ;;
    *)
        echo "usage: $0 [--purge] [--keep-xovi]" >&2
        exit 2
        ;;
    esac
done

problems=0
problem() {
    echo "Problem: $*" >&2
    problems=$((problems + 1))
}
remove() { # files
    local file
    for file in "$@"; do
        rm -f -- "$file" || problem "could not delete $file"
    done
}

# 1. Automatic start first, so that nothing starts the additions again
if [ -f "$AUTOSTART_DIR/autostart.sh" ] || [ -f "$UNIT_DIR/xovi-autostart.timer" ]; then
    echo "Removing the automatic start."
    if ! { [ -f "$AUTOSTART_DIR/autostart.sh" ] &&
        DIR="$AUTOSTART_DIR" UNIT_DIR="$UNIT_DIR" bash "$AUTOSTART_DIR/autostart.sh" uninstall; }; then
        # The script is missing or failed: take out its parts by hand
        systemctl disable xovi-autostart.timer 2>/dev/null
        systemctl stop xovi-autostart.timer xovi-autostart.service 2>/dev/null
        remove "$UNIT_DIR/xovi-autostart.timer" "$UNIT_DIR/xovi-autostart.service" \
            "$AUTOSTART_DIR/autostart.sh" "$AUTOSTART_DIR/versions.txt"
        systemctl daemon-reload 2>/dev/null
    fi
fi

# 2. The standard interface. This happens before files are removed.
was_active=""
if [ -x "$XOVI/stock" ] && mount | grep -q "xochitl.service.d"; then
    was_active=yes
    echo "Returning to the standard interface."
    "$XOVI/stock" >/dev/null 2>&1 || problem "XOVI could not switch back. Restart the tablet."
fi

# 3. What rm2-companion added
systemctl stop ai-helper.service 2>/dev/null
echo "Removing rm2-companion."
for mod in aiChat.qmd aiSettings.qmd aiSleep.qmd homeWidgets.qmd; do
    remove "$QRR/$mod" "$QRR/$mod.new"
done
remove "$XOVI/scripts/post-start/ai-helper.sh" "$XOVI/scripts/pre-stock/ai-helper.sh" \
    "$APP/aihelper" "$APP/aihelper.new" "$APP/sleep.png"

# 4. XOVI, if the easy installer added it and it is used for nothing else
used_for_something_else() {
    [ -d "$TRIPLETAP_DIR" ] && return 0
    [ -n "$(ls "$QRR"/*.qmd "$QRR"/*.rcc "$XOVI"/scripts/p*/* 2>/dev/null)" ] && return 0
    [ -n "$(ls "$XOVI/extensions.d" 2>/dev/null | grep -v -x -F qt-resource-rebuilder.so)" ] && return 0
    [ -n "$(ls "$XOVI/exthome" 2>/dev/null | grep -v -x -F qt-resource-rebuilder)" ] && return 0
    return 1
}
xovi_note="XOVI was left installed."
if [ -f "$XOVI_ADDED" ] && [ -z "$keep_xovi" ]; then
    if used_for_something_else; then
        xovi_note="XOVI was left installed, because something else uses it."
    elif rm -rf -- "${XOVI:?}"; then
        remove "$XOVI_ADDED"
        xovi_note="XOVI, which the easy installer had added, was removed too."
    else
        problem "could not delete $XOVI"
    fi
fi

# 5. Your own data, only when asked
if [ -n "$purge" ]; then
    remove "$APP/config.json" "$APP/.env" "$APP/todo.json" "$APP/saved.json" \
        "$APP/config.json.new" "$APP/.env.new" "$APP/todo.json.new" "$APP/saved.json.new" "$APP/sleep.png.new"
    # Only the folders the installer made
    rm -rf -- "${APP:?}/backup" "${APP:?}/package" || problem "could not delete the installer's folders"
    if [ -d "$APP" ]; then
        rmdir -- "$APP" 2>/dev/null || echo "$APP holds other files and was left in place."
    fi
fi
sync

# 6. Never leave the tablet without its interface
if ! systemctl is-active --quiet xochitl 2>/dev/null; then
    systemctl start xochitl || problem "the interface did not start. Restart the tablet."
fi

echo
if [ -n "$purge" ]; then
    echo "Removed, including your settings, API key, calendar links, to-do list and saved replies."
else
    echo "Removed. Your settings, API key, to-do list and saved replies are still in $APP."
fi
echo "$xovi_note"
[ -z "$was_active" ] || [ ! -x "$XOVI/start" ] || echo "To use your other XOVI mods again, run $XOVI/start."
if [ "$problems" != 0 ]; then
    echo "$problems step(s) did not work: see above. Restarting the tablet gives the standard interface." >&2
    exit 1
fi
