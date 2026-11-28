#!/bin/bash
# Exercise install.sh and uninstall.sh on a stand-in tablet folder. Run it inside
# a container:
#   docker run --rm -v "$PWD:/repo:ro" rust:1-bookworm bash /repo/tools/test-install.sh
# It also runs on a tablet, which checks the scripts against its own tools: it
# works only inside a temporary folder.
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) && [ -d "$T" ] || exit 1
mkdir -p "$T/bin"
printf '#!/bin/bash\necho "systemctl $*" >>"%s/calls"\n' "$T" >"$T/bin/systemctl"
chmod +x "$T/bin/systemctl"
# "mount" shows XOVI as running while the file "active" exists
printf '#!/bin/bash\n[ ! -e "%s/active" ] || echo "tmpfs on /etc/systemd/system/xochitl.service.d type tmpfs"\n' "$T" >"$T/bin/mount"
chmod +x "$T/bin/mount"
export PATH="$T/bin:$PATH"

# A release folder laid out as make-release.sh does it, with a stand-in helper
R="$T/release"
reset() {
    rm -rf "$R" "$T/home" "$T/calls" "$T/active" "$T/units"
    mkdir -p "$R/bin" "$R/mods" "$R/scripts/post-start" "$R/scripts/pre-stock" "$R/autostart"
    cp "$REPO/tablet/install.sh" "$REPO/tablet/uninstall.sh" "$REPO/versions.txt" "$R/"
    cp "$REPO"/mods/*.qmd "$R/mods/"
    cp "$REPO/tablet/post-start/ai-helper.sh" "$R/scripts/post-start/"
    cp "$REPO/tablet/pre-stock/ai-helper.sh" "$R/scripts/pre-stock/"
    cp "$REPO"/tablet/autostart/* "$R/autostart/"
    echo "new helper" >"$R/bin/aihelper"
    sum
    X="$T/home/xovi"
    Q="$X/exthome/qt-resource-rebuilder"
    A="$T/home/ai"
    mkdir -p "$Q" "$X/extensions.d"
    printf '#!/bin/bash\n' >"$X/start"
    printf '#!/bin/bash\n' >"$X/stock"
    chmod +x "$X/start" "$X/stock"
    echo so >"$X/extensions.d/qt-resource-rebuilder.so"
    echo table >"$Q/hashtab"
    echo 'IMG_VERSION="3.30.0.109"' >"$T/os-release"
    echo "reMarkable 2.0" >"$T/machine"
}
sum() { (cd "$R" && find . -type f ! -name SHA256SUMS | sort | while IFS= read -r f; do sha256sum "$f"; done >SHA256SUMS); }
run() { # script, arguments
    HOME_DIR="$T/home" UNIT_DIR="$T/units" OS_RELEASE="$T/os-release" MACHINE_FILE="$T/machine" MIN_FREE_KB=${MIN_FREE_KB:-1} \
        bash "$@" >"$T/out" 2>&1
    code=$?
}
pass=0
fail=0
check() { # description, condition
    if eval "$2"; then pass=$((pass + 1)); echo "  ok    $1"; else fail=$((fail + 1)); echo "  FAIL  $1"; sed 's/^/        /' "$T/out"; fi
}
untouched() { [ "$code" != 0 ] && [ ! -e "$A" ] && [ ! -e "$Q/aiChat.qmd" ] && [ ! -e "$X/scripts" ]; }

echo "refuses, changing nothing"
reset; echo "reMarkable Ferrari" >"$T/machine"; run "$R/install.sh"; check "another model" untouched
reset; echo 'IMG_VERSION="3.31.0.1"' >"$T/os-release"; run "$R/install.sh"; check "untested software" untouched
reset; : >"$T/os-release"; run "$R/install.sh"; check "unreadable software version" untouched
reset; rm "$X/start"; run "$R/install.sh"; check "no XOVI" untouched
reset; rm "$X/extensions.d/qt-resource-rebuilder.so"; run "$R/install.sh"; check "extension missing" untouched
reset; rm "$Q/hashtab"; run "$R/install.sh"; check "lookup table missing" untouched
reset; echo damaged >>"$R/mods/aiChat.qmd"; run "$R/install.sh"; check "damaged file" untouched
reset; rm "$R/mods/aiSleep.qmd"; run "$R/install.sh"; check "missing file" untouched
reset; MIN_FREE_KB=999999999999 run "$R/install.sh"; check "not enough space" untouched

echo "untested software, only when forced"
untested() { reset; echo 'IMG_VERSION="3.31.0.1"' >"$T/os-release"; }
untested; run "$R/install.sh"
check "says how to force it" '[ "$code" != 0 ] && grep -q -- "--force-version" "$T/out"'
untested; run "$R/install.sh" --force-version
check "installs with a warning" '[ "$code" = 0 ] && grep -q "NOT been tested" "$T/out"'
check "names that software in each mod, once" '[ "$(cat "$Q"/ai*.qmd "$Q/homeWidgets.qmd" | grep -c "^VERSION ")" = 4 ] && [ "$(cat "$Q"/ai*.qmd "$Q/homeWidgets.qmd" | grep -c -x "VERSION 3.31.0.1")" = 4 ]'
check "changes nothing else in them" '[ "$(grep -v "^VERSION " "$Q/homeWidgets.qmd")" = "$(grep -v "^VERSION " "$R/mods/homeWidgets.qmd")" ]'
check "records that it was forced, leaving the version list alone" '[ "$(cat "$A/package/forced-version")" = 3.31.0.1 ] && cmp -s "$R/versions.txt" "$A/package/versions.txt"'
echo 'IMG_VERSION="3.30.0.109"' >"$T/os-release"; run "$R/install.sh" --force-version
check "a tested version is installed as usual" '[ "$code" = 0 ] && [ ! -e "$A/package/forced-version" ] && cmp -s "$R/mods/aiChat.qmd" "$Q/aiChat.qmd"'
reset; : >"$T/os-release"; run "$R/install.sh" --force-version; check "never without a readable version" untouched
untested; echo "reMarkable Ferrari" >"$T/machine"; run "$R/install.sh" --force-version; check "never on another model" untouched
untested; echo damaged >>"$R/mods/aiChat.qmd"; run "$R/install.sh" --force-version; check "never with damaged files" untouched
reset; run "$R/install.sh" --wrong; check "rejects an unknown installer option" '[ "$code" = 2 ] && [ ! -e "$A" ]'

echo "installs"
reset; run "$R/install.sh"
check "succeeds" '[ "$code" = 0 ]'
check "puts the helper and four mods in place" '[ -x "$A/aihelper" ] && [ "$(ls "$Q"/*.qmd | wc -l)" = 4 ]'
check "makes the start and stop scripts runnable" '[ -x "$X/scripts/post-start/ai-helper.sh" ] && [ -x "$X/scripts/pre-stock/ai-helper.sh" ]'
check "keeps the settings folder private" '[ "$(stat -c %a "$A")" = 700 ]'
check "does not restart anything or turn on autostart" '[ ! -e "$T/calls" ] && [ ! -e "$T/home/xovi-autostart" ]'
check "leaves no temporary files" '[ -z "$(find "$T/home" -name "*.new")" ]'
check "makes no backup on a clean tablet" '[ ! -e "$A/backup" ]'

echo "upgrades"
echo key >"$A/.env"; echo '{}' >"$A/config.json"; echo '{}' >"$A/todo.json"; echo '{}' >"$A/saved.json"
echo "old mod" >"$Q/aiChat.qmd"; echo "other" >"$Q/someoneElse.qmd"
mkdir -p "$T/home/xovi-autostart"; echo old >"$T/home/xovi-autostart/autostart.sh"
run "$R/install.sh"
check "keeps a copy of what it replaces" '[ "$(cat "$A"/backup/*"$Q/aiChat.qmd")" = "old mod" ]'
check "keeps settings" '[ "$(cat "$A/.env")" = key ]'
check "mentions other mods" 'grep -q "someoneElse.qmd" "$T/out"'
check "updates an installed autostart" 'cmp -s "$R/autostart/autostart.sh" "$T/home/xovi-autostart/autostart.sh" && [ -s "$T/home/xovi-autostart/versions.txt" ]'

echo "removes"
rm -rf "$T/home/xovi-autostart"
run "$A/package/uninstall.sh"
check "takes out the program files" '[ "$code" = 0 ] && [ ! -e "$A/aihelper" ] && [ ! -e "$Q/aiChat.qmd" ] && [ ! -e "$X/scripts/post-start/ai-helper.sh" ]'
check "keeps settings and other mods" '[ -e "$A/.env" ] && [ -e "$A/todo.json" ] && [ -e "$A/saved.json" ] && [ -e "$Q/someoneElse.qmd" ] && [ -e "$Q/hashtab" ]'
run "$A/package/uninstall.sh" --wrong
check "rejects an unknown option" '[ "$code" = 2 ] && [ -e "$A/.env" ]'
echo mine >"$A/unrelated"
cp "$A/package/uninstall.sh" "$T/uninstall.sh"
run "$T/uninstall.sh" --purge
check "purge deletes settings, keeps unrelated files" '[ "$code" = 0 ] && [ ! -e "$A/.env" ] && [ ! -e "$A/config.json" ] && [ ! -e "$A/saved.json" ] && [ ! -e "$A/backup" ] && [ -e "$A/unrelated" ]'

echo "undoes"
reset; echo half >"$Q/aiChat.qmd"; run "$R/uninstall.sh"
check "clears a half-finished installation" '[ "$code" = 0 ] && [ ! -e "$Q/aiChat.qmd" ] && [ -x "$X/start" ]'
run "$R/uninstall.sh"
check "can be run again" '[ "$code" = 0 ]'

reset; run "$R/install.sh"; touch "$T/active"
printf '#!/bin/bash\n[ -e "%s" ] && echo "stock with helper script" >>"%s/calls"\n' "$X/scripts/pre-stock/ai-helper.sh" "$T" >"$X/stock"
run "$R/uninstall.sh"
check "returns to the standard interface before removing files" '[ "$code" = 0 ] && grep -qx "stock with helper script" "$T/calls"'

reset; run "$R/install.sh"
mkdir -p "$T/home/xovi-autostart" "$T/units"
cp "$R/autostart/autostart.sh" "$T/home/xovi-autostart/"
cp "$R/autostart/xovi-autostart.service" "$R/autostart/xovi-autostart.timer" "$T/units/"
run "$R/uninstall.sh"
check "removes the automatic start" '[ "$code" = 0 ] && [ ! -e "$T/units/xovi-autostart.timer" ] && [ ! -e "$T/home/xovi-autostart" ]'
mkdir -p "$T/units"; echo unit >"$T/units/xovi-autostart.timer"
run "$R/uninstall.sh"
check "removes it even without its script" '[ "$code" = 0 ] && [ ! -e "$T/units/xovi-autostart.timer" ]'

added() { reset; run "$R/install.sh"; : >"$A/package/xovi-added"; }
added; run "$R/uninstall.sh"
check "removes XOVI that the easy installer added" '[ "$code" = 0 ] && [ ! -e "$X" ]'
added; echo other >"$Q/someoneElse.qmd"; run "$R/uninstall.sh"
check "keeps it when another mod uses it" '[ "$code" = 0 ] && [ -x "$X/start" ] && [ -e "$Q/someoneElse.qmd" ]'
added; echo so >"$X/extensions.d/other.so"; run "$R/uninstall.sh"
check "keeps it when it has another extension" '[ -x "$X/start" ]'
added; echo s >"$X/scripts/post-start/mine.sh"; run "$R/uninstall.sh"
check "keeps it when it has another script" '[ -x "$X/start" ]'
added; mkdir "$T/home/xovi-tripletap"; run "$R/uninstall.sh"
check "keeps it for the triple-press starter" '[ -x "$X/start" ]'
added; run "$R/uninstall.sh" --keep-xovi
check "keeps it when asked" '[ -x "$X/start" ]'
reset; run "$R/install.sh"; run "$R/uninstall.sh" --purge
check "never removes XOVI you installed yourself" '[ "$code" = 0 ] && [ -x "$X/start" ] && [ ! -e "$A" ]'

reset; run "$R/install.sh"
printf '#!/bin/bash\necho "systemctl $*" >>"%s/calls"\n[ "$1" != is-active ]\n' "$T" >"$T/bin/systemctl"
run "$R/uninstall.sh"
check "starts the interface if it is not running" '[ "$code" = 0 ] && grep -qx "systemctl start xochitl" "$T/calls"'

echo
echo "passed: $pass  failed: $fail"
[ "$fail" = 0 ]
