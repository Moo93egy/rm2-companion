#!/bin/bash
# Exercise autostart.sh against stand-in system commands. Run it inside a container:
#   docker run --rm -v "$PWD:/repo:ro" rust:1-bookworm bash /repo/tools/test-autostart.sh
set -u
REPO=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=$REPO/tablet/autostart/autostart.sh
T=$(mktemp -d) && [ -d "$T" ] || exit 1
mkdir -p "$T/bin" "$T/state"
S="$T/state"
export S

# ---- stand-ins -------------------------------------------------------------
cat >"$T/bin/systemctl" <<'EOF'
#!/bin/bash
case "$1" in
is-active) cat "$S/ui" ;;
show) cat "$S/crashes" ;;
*) echo "systemctl $*" >>"$S/calls" ;;
esac
EOF
cat >"$T/bin/mount" <<'EOF'
#!/bin/bash
[ -e "$S/overlay" ] && echo "tmpfs on /etc/systemd/system/xochitl.service.d type tmpfs"
exit 0
EOF
cat >"$T/bin/fw_printenv" <<'EOF'
#!/bin/bash
cat "$S/$2"
EOF
printf '#!/bin/bash\nexit 1\n' >"$T/bin/pidof"
chmod +x "$T"/bin/*
export PATH="$T/bin:$PATH"

reset() {
    rm -rf "$T/dir" "$T/xovi" "$S"/*
    mkdir -p "$T/dir" "$T/xovi/exthome/qt-resource-rebuilder"
    echo table >"$T/xovi/exthome/qt-resource-rebuilder/hashtab"
    echo 'IMG_VERSION="3.30.0.109"' >"$T/os-release"
    printf '# tested
3.30.0.109

' >"$T/dir/versions.txt"
    echo active >"$S/ui"
    echo 0 >"$S/crashes"
    echo 0 >"$S/upgrade_available"
    echo 0 >"$S/bootcount"
    # start: records the call and applies the scenario in $S/after-start
    cat >"$T/xovi/start" <<'EOF'
#!/bin/bash
echo start >>"$S/calls"
touch "$S/overlay"
[ -f "$S/after-start" ] && (sleep 1.5; . "$S/after-start") >/dev/null 2>&1 &
exit 0
EOF
    cat >"$T/xovi/stock" <<'EOF'
#!/bin/bash
echo stock >>"$S/calls"
rm -f "$S/overlay"
EOF
    chmod +x "$T/xovi/start" "$T/xovi/stock"
}

go() { DIR="$T/dir" XOVI="$T/xovi" OS_RELEASE="$T/os-release" ACTIVE_WAIT=2 WATCH_SECONDS=4 POLL=1 bash "$SCRIPT" run >"$S/out" 2>&1; echo $? >"$S/code"; }
called() { local n; n=$(grep -c "^$1\$" "$S/calls" 2>/dev/null); echo "${n:-0}"; }
pass=0
fail=0
check() { # description, condition
    if eval "$2"; then pass=$((pass + 1)); echo "  ok    $1"; else fail=$((fail + 1)); echo "  FAIL  $1"; sed 's/^/        /' "$S/out"; fi
}

echo "healthy start"
reset; go
check "starts once and never reverts" '[ "$(called start)" = 1 ] && [ "$(called stock)" = 0 ]'
check "clears the attempt record" '[ ! -e "$T/dir/attempt-pending" ] && [ ! -e "$T/dir/failures" ]'

echo "interface crashes after starting"
reset; echo 'echo 1 >"$S/crashes"' >"$S/after-start"; go
check "returns to the standard interface" '[ "$(called stock)" = 1 ]'
check "keeps the attempt as unconfirmed" '[ -e "$T/dir/attempt-pending" ]'
rm "$S/calls"; echo 0 >"$S/crashes"; go
check "next boot does not start" '[ "$(called start)" = 0 ] && [ "$(cat "$T/dir/failures")" = 1 ]'
go
check "the boot after tries again" '[ "$(called start)" = 1 ]'

echo "reboot during the watch, twice in a row"
reset; date >"$T/dir/attempt-pending"; go
check "first time: skips" '[ "$(called start)" = 0 ] && [ ! -e "$T/dir/disabled" ]'
date >"$T/dir/attempt-pending"; go
check "second time: switches itself off" '[ -e "$T/dir/disabled" ] && [ "$(called start)" = 0 ]'
go
check "stays off" '[ "$(called start)" = 0 ]'

echo "interface does not come back"
reset; echo 'echo inactive >"$S/ui"' >"$S/after-start"
sed -i 's/(sleep 1.5; . "$S\/after-start") >\/dev\/null 2>&1 &/. "$S\/after-start"/' "$T/xovi/start"; go
check "returns to the standard interface" '[ "$(called stock)" = 1 ] && [ -e "$T/dir/attempt-pending" ]'

echo "switched off by hand during the watch"
reset; echo 'rm -f "$S/overlay"' >"$S/after-start"; go
check "not counted as a failure" '[ "$(called stock)" = 0 ] && [ ! -e "$T/dir/attempt-pending" ]'

echo "interface stopped cleanly during the watch (as a backup tool does)"
reset; echo 'echo inactive >"$S/ui"' >"$S/after-start"; go
check "left alone" '[ "$(called stock)" = 0 ] && [ ! -e "$T/dir/attempt-pending" ]'

echo "reasons not to start"
reset; echo 'IMG_VERSION="3.31.0.1"' >"$T/os-release"; go
check "different software version" '[ "$(called start)" = 0 ]'
reset; : >"$T/os-release"; go
check "software version unreadable" '[ "$(called start)" = 0 ]'
reset; rm "$T/dir/versions.txt"; go
check "no version list" '[ "$(called start)" = 0 ]'
reset; echo 'IMG_VERSION="3.30.0.10"' >"$T/os-release"; go
check "part of a listed number" '[ "$(called start)" = 0 ]'
reset; echo 1 >"$S/upgrade_available"; go
check "update waiting for confirmation" '[ "$(called start)" = 0 ]'
reset; echo 1 >"$S/bootcount"; go
check "unfinished boot" '[ "$(called start)" = 0 ]'
reset; rm "$S/upgrade_available"; go
check "boot state unreadable" '[ "$(called start)" = 0 ]'
reset; rm "$T/xovi/exthome/qt-resource-rebuilder/hashtab"; go
check "lookup table missing" '[ "$(called start)" = 0 ]'
reset; touch "$S/overlay"; go
check "already running" '[ "$(called start)" = 0 ]'
reset; echo inactive >"$S/ui"; go
check "standard interface not running" '[ "$(called start)" = 0 ] && [ ! -e "$T/dir/attempt-pending" ]'
reset; echo "by test" >"$T/dir/disabled"; go
check "off switch" '[ "$(called start)" = 0 ]'

echo "a second listed version"
reset; echo "3.31.0.1   # added later" >>"$T/dir/versions.txt"; echo 'IMG_VERSION="3.31.0.1"' >"$T/os-release"; go
check "starts" '[ "$(called start)" = 1 ]'

echo "install and uninstall"
reset; rm -rf "$T/dir" "$T/units"
admin() { DIR="$T/dir" XOVI="$T/xovi" UNIT_DIR="$T/units" bash "$1" "$2" >"$S/out" 2>&1; }
# lay the files out as the release does
mkdir -p "$T/release/autostart"
cp "$REPO"/tablet/autostart/* "$T/release/autostart/"
cp "$REPO/versions.txt" "$T/release/"
admin "$T/release/autostart/autostart.sh" install
check "install copies the files" '[ -x "$T/dir/autostart.sh" ] && [ -s "$T/dir/versions.txt" ] && [ -s "$T/units/xovi-autostart.timer" ]'
check "install enables without starting" 'grep -q "systemctl enable xovi-autostart.timer" "$S/calls" && ! grep -q "systemctl start" "$S/calls" && [ "$(called start)" = 0 ]'
admin "$T/dir/autostart.sh" uninstall
check "uninstall removes the files" '[ ! -e "$T/dir" ] && [ ! -e "$T/units/xovi-autostart.timer" ]'

echo
echo "passed: $pass  failed: $fail"
[ "$fail" = 0 ]
