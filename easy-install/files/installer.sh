#!/bin/bash
# The easy installer for macOS and Linux:  bash installer.sh install|start|uninstall
# It never sees or stores your password: you type it into your computer's SSH program.
# Keep this working with the old bash that macOS includes.
set -euo pipefail

FILES=$(cd "$(dirname "$0")" && pwd)
ACTION=${1:-install}
TABLET=${RM2_TABLET:-10.11.99.1}
XOVI_URL=https://github.com/asivery/rm-xovi-extensions/releases/download/v19-23052026/xovi-arm32.tar.gz
# The next two are replaced only by the tests
XOVI_SHA=${RM2_XOVI_SHA256:-9aa00537ad41e9be0c3151992bfc25106465318cf5bb4c41cf59b3ddd4866377}
SSH=${RM2_SSH:-ssh}

stop() {
    printf '\nSTOPPED: %s\n' "$*" >&2
    exit 1
}

checksum() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'
}

case $ACTION in
install | start | uninstall) ;;
*)
    echo "usage: $0 install | start | uninstall" >&2
    exit 2
    ;;
esac

printf '\nrm2-companion for the reMarkable 2: %s\n\n' "$ACTION"
for program in "$SSH" tar curl; do
    command -v "$program" >/dev/null 2>&1 || stop "the program '$program' is missing on this computer."
done

# Check for the files before asking anything. In the project's source folder the
# uninstaller is with the other tablet scripts, and a release is there only if one
# was built.
release="$FILES/rm2-companion.tar.gz"
built="$FILES/../../release/rm2-companion.tar.gz"
[ -s "$release" ] || [ ! -s "$built" ] || release=$built
uninstaller="$FILES/uninstall.sh"
[ -f "$uninstaller" ] || uninstaller="$FILES/../../tablet/uninstall.sh"
if [ "$ACTION" = install ] && { [ ! -s "$release" ] || [ ! -s "$release.sha256" ]; }; then
    stop "this folder has nothing to install. Download rm2-companion-easy.zip from the project's Releases page, unzip it, and run Install from there. Nothing was changed."
fi
if [ "$ACTION" = uninstall ] && [ ! -f "$uninstaller" ]; then
    stop "the uninstaller is missing. Download rm2-companion-easy.zip from the project's Releases page and unzip all of it. Nothing was changed."
fi

extra=""
answer=""
if [ "$ACTION" = install ]; then
    cat <<'EOF'
Before you continue:
  * reMarkable 2 only, with software 3.30.0.109. Anything else is refused.
  * Back up your notebooks, and turn off automatic updates.
  * Connect the tablet with its USB cable, wake it, and close any open notebook.
  * Find your password on the tablet: Settings > Help > Copyright and licenses.

This is unofficial software with no warranty, tested on one reMarkable 2.
It changes how your tablet's interface runs. You use it at your own risk.

EOF
    if [ -z "${RM2_YES:-}" ]; then
        read -r -p "Type YES to continue: " answer || true
        [ "$(printf '%s' "$answer" | tr '[:lower:]' '[:upper:]')" = YES ] || stop "nothing was changed."
    fi
else
    echo "Connect the tablet with its USB cable, wake it, and close any open notebook."
    [ -n "${RM2_YES:-}" ] || read -r -p "Press Return to continue." answer || true
fi
if [ "$ACTION" = uninstall ]; then
    answer=${RM2_PURGE:-}
    if [ -z "${RM2_YES:-}" ]; then
        printf '\nYour settings, API key, calendar links, to-do list and saved replies can stay on the tablet.\n'
        read -r -p "Type DELETE to delete them too, or press Return to keep them: " answer || true
    fi
    [ "$answer" != DELETE ] || extra=purge
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/rm2c.XXXXXX")
trap 'rm -rf "$work"' EXIT
cp "$FILES/tablet-setup.sh" "$work/setup.sh"
names="setup.sh"

if [ "$ACTION" = uninstall ]; then
    cp "$uninstaller" "$work/uninstall.sh"
    names="$names uninstall.sh"
fi

if [ "$ACTION" = install ]; then
    [ "$(checksum "$release")" = "$(awk '{print $1; exit}' "$release.sha256")" ] ||
        stop "the download is damaged. Download and unzip it again."

    xovi="$FILES/xovi-arm32.tar.gz"
    if [ ! -s "$xovi" ] || [ "$(checksum "$xovi")" != "$XOVI_SHA" ]; then
        echo "Downloading XOVI (about 6 MB) from its official release on GitHub..."
        curl -fsSL -o "$xovi.part" "$XOVI_URL" || stop "XOVI could not be downloaded. Check your internet connection."
        if [ "$(checksum "$xovi.part")" != "$XOVI_SHA" ]; then
            rm -f "$xovi.part"
            stop "the XOVI download is not the expected file, so it was deleted. Nothing was changed."
        fi
        mv -f "$xovi.part" "$xovi"
    fi
    cp "$release" "$xovi" "$work/"
    names="$names rm2-companion.tar.gz xovi-arm32.tar.gz"
fi

# Keep macOS from adding its hidden helper files
export COPYFILE_DISABLE=1
(cd "$work" && tar -cf bundle.tar $names)

# Everything goes over one connection, so the password is asked for once
remote="rm -rf /tmp/rm2c && mkdir -p /tmp/rm2c && tar -xf - -C /tmp/rm2c && bash /tmp/rm2c/setup.sh $ACTION $extra"
printf '\nConnecting to the tablet. Type its password when asked, then press Return.\n'
printf 'Nothing appears while you type the password.\n\n'
status=0
"$SSH" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 "root@$TABLET" "$remote" <"$work/bundle.tar" || status=$?
if [ "$status" = 255 ]; then
    cat >&2 <<EOF

The tablet could not be reached or did not accept the password.
  * Is the USB cable connected and the tablet awake?
  * Is the password typed exactly as the tablet shows it?
  * If the message above says the host identification has CHANGED (normal after
    a software update), run this, then try again:  ssh-keygen -R $TABLET
EOF
    stop "no connection."
fi
[ "$status" = 0 ] || stop "see the message above."
printf '\nFinished.\n'
