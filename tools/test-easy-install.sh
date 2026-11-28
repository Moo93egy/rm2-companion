#!/bin/bash
# Exercise the easy installer on a stand-in tablet. "ssh" is replaced by a script
# that runs the tablet's part here, so nothing is contacted or downloaded.
# Run it inside a throwaway container:
#   docker run --rm -v "$PWD:/repo:ro" rust:1-bookworm bash /repo/tools/test-easy-install.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) && [ -d "$T" ] || exit 1
mkdir -p "$T/bin"
export T

# ---- stand-ins -------------------------------------------------------------
stub() { # name, body
    printf '#!/bin/bash\n%s\n' "$2" >"$T/bin/$1"
    chmod +x "$T/bin/$1"
}
stub ssh 'echo "$*" >>"$T/ssh-calls"; [ ! -e "$T/ssh-fail" ] || exit 255; exec bash -c "${@: -1}"'
stub systemctl 'echo "systemctl $*" >>"$T/calls"
case "$*" in
"is-active --quiet ai-helper") [ -e "$T/helper-running" ] ;;
"is-active --quiet xochitl") [ ! -e "$T/ui-down" ] && [ ! -e "$T/ui-stays-down" ] ;;
"show xochitl"*) echo 0 ;;
"start xochitl") rm -f "$T/ui-down" ;;
esac'
stub pidof 'exit 1'
stub journalctl 'cat "$T/journal" 2>/dev/null; true'
stub mount '[ ! -e "$T/active" ] || echo "tmpfs on /etc/systemd/system/xochitl.service.d type tmpfs"'
stub curl 'echo curl >>"$T/curl-calls"
while [ $# -gt 0 ]; do [ "$1" != -o ] || out=$2; shift; done
if [ -e "$T/bad-download" ]; then echo junk >"$out"; else cp "$T/xovi-download.tar.gz" "$out"; fi'
export PATH="$T/bin:$PATH"

# A pretend XOVI download
mkdir -p "$T/pack/xovi/extensions.d" "$T/pack/xovi/exthome/qt-resource-rebuilder"
echo so >"$T/pack/xovi/extensions.d/qt-resource-rebuilder.so"
cat >"$T/pack/xovi/start" <<'EOF'
#!/bin/bash
echo start >>"$T/calls"
[ ! -e "$T/start-fails" ] || exit 1
rm -f "$T/ui-down"
[ -e "$T/no-helper" ] || touch "$T/helper-running"
EOF
cat >"$T/pack/xovi/stock" <<'EOF'
#!/bin/bash
echo stock >>"$T/calls"
EOF
cat >"$T/pack/xovi/rebuild_hashtable" <<'EOF'
#!/bin/bash
read -r _ || exit 9 # the real one waits for Enter
echo rebuild >>"$T/calls"
touch "$T/ui-down"
table="$(dirname "$0")/exthome/qt-resource-rebuilder/hashtab"
rm -f "$table"
[ ! -e "$T/rebuild-hangs" ] || exec sleep 30 >/dev/null 2>&1
[ -e "$T/rebuild-fails" ] || echo table >"$table"
EOF
chmod +x "$T/pack/xovi/start" "$T/pack/xovi/stock" "$T/pack/xovi/rebuild_hashtable"
tar -C "$T/pack" -czf "$T/xovi-download.tar.gz" xovi

# A release as make-release.sh lays it out, with a stand-in helper
R="$T/build/rm2-companion"
mkdir -p "$R/bin" "$R/mods" "$R/scripts/post-start" "$R/scripts/pre-stock" "$R/autostart"
cp "$REPO/tablet/install.sh" "$REPO/tablet/uninstall.sh" "$REPO/versions.txt" "$R/"
cp "$REPO"/mods/*.qmd "$R/mods/"
cp "$REPO/tablet/post-start/ai-helper.sh" "$R/scripts/post-start/"
cp "$REPO/tablet/pre-stock/ai-helper.sh" "$R/scripts/pre-stock/"
cp "$REPO"/tablet/autostart/* "$R/autostart/"
# The stand-in helper notes the keys it is given, and refuses the word "refused"
cat >"$R/bin/aihelper" <<'EOF'
#!/bin/sh
[ "$1" = set-key ] || exit 0
read -r key
case $key in *refused*) echo "That doesn't look like an API key." >&2; exit 1 ;; esac
echo "$2 $key" >>"$T/keys"
EOF
(cd "$R" && find . -type f ! -name SHA256SUMS | sort | while IFS= read -r f; do sha256sum "$f"; done >SHA256SUMS)
tar -C "$T/build" -czf "$T/build/rm2-companion.tar.gz" rm2-companion
(cd "$T/build" && sha256sum rm2-companion.tar.gz >rm2-companion.tar.gz.sha256)
python3 "$REPO/tools/make_easy_zip.py" "$REPO/easy-install" "$T/build/rm2-companion.tar.gz" "$T/build/easy.zip" >/dev/null || exit 1

export RM2_SSH="$T/bin/ssh"
export RM2_XOVI_SHA256=$(sha256sum "$T/xovi-download.tar.gz" | cut -d' ' -f1)
export HOME_DIR="$T/home" OS_RELEASE="$T/os-release" MACHINE_FILE="$T/machine"
export MIN_FREE_KB=1 HELPER_WAIT=2 REBUILD_LIMIT=3 FORCE_WATCH=5 UNIT_DIR="$T/units"
X="$T/home/xovi"
Q="$X/exthome/qt-resource-rebuilder"
A="$T/home/ai"
E="$T/download/rm2-companion-easy"

reset() {
    rm -rf "$T/home" "$T/download" "$T"/calls "$T"/ssh-calls "$T"/curl-calls "$T"/ssh-fail "$T"/bad-download \
        "$T"/helper-running "$T"/ui-down "$T"/start-fails "$T"/no-helper "$T"/rebuild-fails "$T"/rebuild-hangs "$T"/active "$T"/units "$T"/keys "$T"/journal "$T"/ui-stays-down
    mkdir -p "$T/home" "$T/download"
    python3 -m zipfile -e "$T/build/easy.zip" "$T/download"
    echo 'IMG_VERSION="3.30.0.109"' >"$T/os-release"
    echo "reMarkable 2.0" >"$T/machine"
}
run() { # action; RM2_YES defaults to on
    RM2_YES=${RM2_YES-1} bash "$E/files/installer.sh" "$@" >"$T/out" 2>&1 </dev/null
    code=$?
}
count() { grep -c -x "$1" "$T/calls" 2>/dev/null || true; }
pass=0
fail=0
check() { # description, condition
    if eval "$2"; then pass=$((pass + 1)); echo "  ok    $1"; else fail=$((fail + 1)); echo "  FAIL  $1"; sed 's/^/        /' "$T/out"; fi
}
said() { grep -q -- "$1" "$T/out"; }

echo "the download"
reset
: >"$T/out"
check "has the double-click files and the release" '[ -f "$E/Windows - Install.bat" ] && [ -f "$E/Mac - Install.command" ] && [ -f "$E/READ ME FIRST.txt" ] && [ -f "$E/files/rm2-companion.tar.gz" ]'
check "marks the Mac files as programs" 'python3 -c "import sys,zipfile; z=zipfile.ZipFile(sys.argv[1]); sys.exit(not all((i.external_attr>>16)&0o111 for i in z.infolist() if i.filename.endswith((\".command\",\".sh\"))))" "$T/build/easy.zip"'
check "uses Windows line endings for Windows" 'grep -q $'"'"'\r'"'"' "$E/Windows - Install.bat" && grep -q $'"'"'\r'"'"' "$E/files/installer.ps1"'
check "uses Unix line endings for the tablet and Mac" '! grep -q $'"'"'\r'"'"' "$E/files/tablet-setup.sh" "$E/files/installer.sh" "$E/Mac - Install.command"'

echo "refuses safely"
reset; echo no | bash "$E/files/installer.sh" install >"$T/out" 2>&1; code=$?
check "without YES nothing happens" '[ $code != 0 ] && [ ! -e "$T/ssh-calls" ] && [ ! -e "$T/curl-calls" ]'
reset; touch "$T/bad-download"; run install
check "a wrong XOVI download is deleted, tablet not contacted" '[ $code != 0 ] && [ ! -e "$T/ssh-calls" ] && ! ls "$E"/files/xovi* >/dev/null 2>&1'
reset; echo damaged >>"$E/files/rm2-companion.tar.gz"; run install
check "a damaged release stops before connecting" '[ $code != 0 ] && [ ! -e "$T/ssh-calls" ] && said damaged'
reset; echo 'IMG_VERSION="3.29.1.0"' >"$T/os-release"; run install
check "other software: nothing changed on the tablet" '[ $code != 0 ] && said "Nothing was changed" && [ ! -e "$X" ] && [ ! -e "$A" ]'
reset; echo "reMarkable Ferrari" >"$T/machine"; run install
check "other model: nothing changed on the tablet" '[ $code != 0 ] && [ ! -e "$X" ] && [ ! -e "$A" ]'
reset; mkdir -p "$X"; run install
check "incomplete XOVI is left alone" '[ $code != 0 ] && said incomplete && [ ! -e "$A" ]'
reset; touch "$T/ssh-fail"; run install
check "no connection is explained" '[ $code != 0 ] && said "could not be reached" && said ssh-keygen'

echo "installs"
reset; run install
check "a new tablet gets XOVI, the table, the mods and a start" '[ $code = 0 ] && [ -x "$X/start" ] && [ -s "$Q/hashtab" ] && [ -f "$Q/aiChat.qmd" ] && [ -x "$A/aihelper" ] && [ $(count rebuild) = 1 ] && [ $(count start) = 1 ] && said Done'
check "over a single connection" '[ $(wc -l <"$T/ssh-calls") = 1 ]'
check "remembers the software the table was made for" '[ "$(cat "$A/package/hashtab-version")" = 3.30.0.109 ]'
check "does not turn on automatic start" '[ ! -e "$T/home/xovi-autostart" ]'
echo keep >"$X/mine"; echo secret >"$A/config.json"; run install
check "installing again keeps XOVI and settings, no rebuild" '[ $code = 0 ] && [ -f "$X/mine" ] && [ -f "$A/config.json" ] && [ $(count rebuild) = 1 ] && [ $(count start) = 2 ]'
check "and downloads XOVI only once" '[ $(wc -l <"$T/curl-calls") = 1 ]'
echo 3.0 >"$A/package/hashtab-version"; run install
check "a table from other software is rebuilt" '[ $code = 0 ] && [ $(count rebuild) = 2 ]'

echo "recovers"
reset; touch "$T/rebuild-fails"; run install
check "failed preparation brings the interface back" '[ $code != 0 ] && [ $(count stock) = 1 ] && grep -q "systemctl start xochitl" "$T/calls" && [ ! -e "$T/ui-down" ] && [ ! -e "$Q/aiChat.qmd" ]'
reset; touch "$T/rebuild-hangs"; run install
check "preparation that hangs is stopped" '[ $code != 0 ] && [ ! -e "$T/ui-down" ] && said "did not finish"'
reset; touch "$T/start-fails"; run install
check "a failed start returns to the standard interface" '[ $code != 0 ] && [ $(count stock) = 1 ] && said "did not start"'
reset; touch "$T/no-helper"; run install
check "a helper that does not start is reported" '[ $code != 0 ] && said "helper did not start"'

echo "starts and uninstalls"
reset; run start
check "start refuses when not installed" '[ $code != 0 ] && said "not installed"'
reset; run install; rm -f "$T/helper-running"; run start
check "start brings the additions back" '[ $code = 0 ] && [ $(count start) = 2 ] && [ $(count rebuild) = 1 ]'
echo 'IMG_VERSION="3.31.0.1"' >"$T/os-release"; run start
check "start refuses after a software change" '[ $code != 0 ] && [ $(count start) = 2 ]'
echo 'IMG_VERSION="3.30.0.109"' >"$T/os-release"; echo secret >"$A/config.json"; touch "$T/active"; run uninstall
check "uninstall returns to standard and keeps settings" '[ $code = 0 ] && [ ! -e "$A/aihelper" ] && [ ! -e "$Q/aiChat.qmd" ] && [ -f "$A/config.json" ] && [ $(count stock) = 1 ]'
check "and takes out the XOVI it added" '[ ! -e "$X" ]'
reset; mkdir -p "$T/home"; cp -r "$T/pack/xovi" "$X"; run install; run uninstall
check "XOVI that was there before stays" '[ $code = 0 ] && [ -x "$X/start" ] && [ ! -e "$A/aihelper" ]'
reset; touch "$T/rebuild-fails"; run install; rm "$T/rebuild-fails"; run uninstall
check "uninstall undoes a failed installation" '[ $code = 0 ] && [ ! -e "$X" ]'
reset; run uninstall
check "uninstall with nothing installed is harmless" '[ $code = 0 ] && [ ! -e "$X" ]'
reset; run install; echo secret >"$A/config.json"; RM2_PURGE=DELETE run uninstall
check "uninstall can delete the settings too" '[ $code = 0 ] && [ ! -e "$A/config.json" ] && [ ! -e "$A/aihelper" ]'

echo "from the project's source folder"
reset; run install
mkdir -p "$T/source"; cp -r "$REPO/easy-install" "$REPO/tablet" "$T/source/"
E="$T/source/easy-install"; run uninstall
check "uninstall works there" '[ $code = 0 ] && [ ! -e "$A/aihelper" ] && [ ! -e "$X" ]'
rm -f "$T/ssh-calls"; run install
check "install there says what to download, without connecting" '[ $code != 0 ] && said rm2-companion-easy.zip && [ ! -e "$T/ssh-calls" ]'
mkdir -p "$T/source/release"; cp "$T"/build/rm2-companion.tar.gz* "$T/source/release/"; run install
check "with a built release, install works there" '[ $code = 0 ] && [ -x "$A/aihelper" ]'
E="$T/download/rm2-companion-easy"

echo "the AI key"
reset; RM2_PROVIDER=openai RM2_KEY=sk-test-key-0000000000000 run install
check "is saved on the tablet for the chosen service" '[ $code = 0 ] && [ "$(cat "$T/keys")" = "openai sk-test-key-0000000000000" ]'
check "is not on the command line, shown, or left behind" '! grep -q "sk-test" "$T/ssh-calls" "$T/out" && [ ! -e /tmp/rm2c/ai-key ]'
reset; run install
check "can be skipped" '[ $code = 0 ] && [ ! -e "$T/keys" ]'
reset; RM2_PROVIDER=google RM2_KEY=refused-key-0000000000000 run install
check "a refused key does not stop the installation" '[ $code = 0 ] && said "not saved" && [ -x "$A/aihelper" ] && [ ! -e /tmp/rm2c/ai-key ]'
typed() { printf '%b' "$1" | bash "$E/files/installer.sh" install >"$T/out" 2>&1; code=$?; }
reset; typed 'YES\n3\nsk-or-v1-typed00000000000000\n'
check "is asked for after YES" '[ $code = 0 ] && [ "$(cat "$T/keys")" = "openrouter sk-or-v1-typed00000000000000" ] && ! said typed0000'
reset; typed 'YES\n1\nsk-wrong-service-000000000000\nAIza-typed-00000000000\n'
check "a key for another service is asked for again" '[ $code = 0 ] && said "another of the three" && [ "$(cat "$T/keys")" = "google AIza-typed-00000000000" ]'
reset; typed 'YES\n2\nshort\nbad key!\nnope\n'
check "gives up politely after three wrong tries" '[ $code = 0 ] && said "No key was added" && [ ! -e "$T/keys" ]'
reset; typed 'YES\n\n'
check "pressing Return skips the question" '[ $code = 0 ] && [ ! -e "$T/keys" ]'

echo "untested software"
untested() { reset; echo 'IMG_VERSION="3.31.0.1"' >"$T/os-release"; }
untested; run install
check "warns and changes nothing without the exact words" '[ $code != 0 ] && said "WARNING" && said "Nothing was changed" && [ ! -e "$X" ] && [ $(wc -l <"$T/ssh-calls") = 1 ]'
untested; RM2_ACCEPT=yes run install
check "a plain yes is not enough" '[ $code != 0 ] && [ ! -e "$X" ] && [ ! -e "$A" ]'
untested; RM2_ACCEPT="I ACCEPT THE RISK" run install
check "installs once the risk is accepted" '[ $code = 0 ] && [ $(wc -l <"$T/ssh-calls") = 2 ] && [ "$(cat "$A/package/forced-version")" = 3.31.0.1 ] && grep -qx "VERSION 3.31.0.1" "$Q/aiChat.qmd" && said "No crash or loading error was seen"'
rm -f "$T/helper-running"; run start
check "start then works for that version, and watches" '[ $code = 0 ] && said Watching && [ $(count start) = 2 ]'
echo 'IMG_VERSION="3.32.0.1"' >"$T/os-release"; run start
check "but not for yet another version" '[ $code != 0 ] && [ $(count start) = 2 ]'
echo 'IMG_VERSION="3.30.0.109"' >"$T/os-release"; run install
check "installing on tested software forgets the exception" '[ $code = 0 ] && [ ! -e "$A/package/forced-version" ] && ! said Watching'
untested; echo "[qmldiff]: Error while processing a file" >"$T/journal"; echo secret >"$T/keys"
RM2_ACCEPT="I ACCEPT THE RISK" run install
check "a loading error takes the additions out" '[ $code != 0 ] && said "did not fit" && [ ! -e "$Q/aiChat.qmd" ] && [ ! -e "$A/aihelper" ] && [ -x "$X/start" ]'
untested; touch "$T/ui-stays-down"; RM2_ACCEPT="I ACCEPT THE RISK" run install
check "a crash takes the additions out" '[ $code != 0 ] && said "crashed" && [ ! -e "$Q/aiChat.qmd" ]'
reset; echo "[qmldiff]: Error while processing a file" >"$T/journal"; run install
check "tested software is not watched" '[ $code = 0 ] && [ -f "$Q/aiChat.qmd" ]'
untested; echo "reMarkable Ferrari" >"$T/machine"; RM2_ACCEPT="I ACCEPT THE RISK" run install
check "another model is refused even then" '[ $code != 0 ] && [ ! -e "$X" ]'

echo
echo "passed: $pass  failed: $fail"
[ "$fail" = 0 ]
