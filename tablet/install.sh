#!/bin/bash
# Install rm2-companion on a reMarkable 2. Run on the tablet from the unpacked
# release folder:  bash install.sh
#
# It checks the tablet first and changes nothing if a check fails. It does not
# restart the interface and does not turn on automatic start.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
HOME_DIR=${HOME_DIR:-/home/root}
XOVI=${XOVI:-$HOME_DIR/xovi}
APP=${APP:-$HOME_DIR/ai} # the helper expects this folder
AUTOSTART_DIR=${AUTOSTART_DIR:-$HOME_DIR/xovi-autostart}
OS_RELEASE=${OS_RELEASE:-/etc/os-release}
MACHINE_FILE=${MACHINE_FILE:-/sys/devices/soc0/machine}
MIN_FREE_KB=${MIN_FREE_KB:-40000}
QRR="$XOVI/exthome/qt-resource-rebuilder"
MODS="aiChat.qmd aiSettings.qmd aiSleep.qmd homeWidgets.qmd"

stop() {
    echo "Not installed: $*" >&2
    exit 1
}

# ---- checks ----------------------------------------------------------------
[ "$(cat "$MACHINE_FILE" 2>/dev/null)" = "reMarkable 2.0" ] || stop "this is for the reMarkable 2 only."

version=$(sed -n 's/^IMG_VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$OS_RELEASE")
supported=$(sed 's/#.*//; s/[[:space:]]//g' "$HERE/versions.txt" | grep -v '^$')
if [ -z "$version" ] || ! grep -qxF -- "$version" <<<"$supported"; then
    stop "software '$version' is not supported. Supported: $(echo $supported)."
fi

[ -x "$XOVI/start" ] && [ -x "$XOVI/stock" ] || stop "XOVI is not installed in $XOVI. Install it first (see the README)."
[ -f "$XOVI/extensions.d/qt-resource-rebuilder.so" ] || stop "the XOVI extension qt-resource-rebuilder is missing."
[ -s "$QRR/hashtab" ] || stop "the lookup table is missing. Run $XOVI/rebuild_hashtable first."

# The tablet has BusyBox tools: use only their options here
(cd "$HERE" && sha256sum -c SHA256SUMS) >/dev/null 2>&1 || stop "the release files are incomplete or damaged."

free=$(df -Pk "$HOME_DIR" | awk 'NR == 2 { print $4 }')
[ "${free:-0}" -ge "$MIN_FREE_KB" ] || stop "less than $((MIN_FREE_KB / 1000)) MB free in $HOME_DIR."

# ---- install ---------------------------------------------------------------
backup="$APP/backup/$(date +%Y%m%d-%H%M%S)-$$"
mkdir -p "$APP" "$QRR" "$XOVI/scripts/post-start" "$XOVI/scripts/pre-stock"
chmod 700 "$APP"

# Copy to a temporary name and rename, so a running program can be replaced and
# an interrupted copy never leaves half a file. Anything replaced is kept.
put() { # source destination mode
    if [ -e "$2" ] && ! cmp -s "$1" "$2"; then
        mkdir -p "$backup$(dirname "$2")"
        cp -p "$2" "$backup$2"
    fi
    cp "$1" "$2.new"
    chmod "$3" "$2.new"
    mv -f "$2.new" "$2"
}

put "$HERE/bin/aihelper" "$APP/aihelper" 755
for mod in $MODS; do
    put "$HERE/mods/$mod" "$QRR/$mod" 644
done
put "$HERE/scripts/post-start/ai-helper.sh" "$XOVI/scripts/post-start/ai-helper.sh" 755
put "$HERE/scripts/pre-stock/ai-helper.sh" "$XOVI/scripts/pre-stock/ai-helper.sh" 755

# Keep what is needed to remove everything later
mkdir -p "$APP/package/autostart"
cp "$HERE/uninstall.sh" "$HERE/versions.txt" "$APP/package/"
cp "$HERE"/autostart/* "$APP/package/autostart/"

# An automatic start installed earlier gets the new script and version list
if [ -d "$AUTOSTART_DIR" ] && [ -f "$AUTOSTART_DIR/autostart.sh" ]; then
    put "$HERE/autostart/autostart.sh" "$AUTOSTART_DIR/autostart.sh" 755
    put "$HERE/versions.txt" "$AUTOSTART_DIR/versions.txt" 644
fi
sync

echo "Installed for software $version."
[ -d "$backup" ] && echo "Replaced files were copied to $backup"
others=$(cd "$QRR" && ls -- *.qmd 2>/dev/null | grep -v -x -F -e aiChat.qmd -e aiSettings.qmd -e aiSleep.qmd -e homeWidgets.qmd || true)
[ -z "$others" ] || echo "Other mods are present and could clash: $(echo $others)"
cat <<EOF

Next:
  1. Close any open notebook.
  2. Start (the interface restarts):   $XOVI/start
  3. On the tablet, open Settings > AI Chat and enter your API key and city.
Return to the standard interface:      $XOVI/stock
Remove everything:                     bash $APP/package/uninstall.sh
Optional automatic start after reboot: see the README before turning it on.
EOF
