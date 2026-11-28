#!/usr/bin/env bash
# Try the mods against another software version, on the PC only.
#
# Usage: check-compat.sh XOCHITL_OR_IMAGE VERSION HASHTAB
#   XOCHITL_OR_IMAGE  /usr/bin/xochitl copied from a tablet, or a .img.gz copy of
#                     a system partition
#   VERSION           its software version, for example 3.30.0.109
#   HASHTAB           a lookup table built on a tablet (see the README)
# Needs Docker and Python 3.14 or later (set PYTHON if it is not "python3").
set -euo pipefail
. "$(dirname "$0")/common.sh"
[ $# = 3 ] || { echo "usage: $0 XOCHITL_OR_IMAGE VERSION HASHTAB" >&2; exit 2; }
INPUT=$1 VERSION=$2 TABLE=$3
PYTHON=${PYTHON:-python3}
[ -s "$INPUT" ] || { echo "no file at $INPUT" >&2; exit 1; }
[ -s "$TABLE" ] || { echo "no lookup table at $TABLE" >&2; exit 1; }
case $VERSION in *[!0-9.]* | "") echo "not a version number: $VERSION" >&2; exit 2 ;; esac

mkdir -p "$REPO/check"
OUT=$(mktemp -d "$REPO/check/$VERSION-XXXXXX")
binary=$INPUT
case $INPUT in
*.img.gz)
    # Take xochitl out of the partition image without mounting it
    docker run --rm -v "$(hostpath "$INPUT"):/image.gz:ro" -v "$(hostpath "$OUT"):/out" "$IMAGE_RUST" bash -euc '
        gzip -dc /image.gz >/tmp/part.img
        debugfs -R "dump /usr/bin/xochitl /out/xochitl" /tmp/part.img 2>/dev/null'
    binary=$OUT/xochitl
    ;;
esac

TARGET_VERSION=$VERSION "$PYTHON" -I "$(hostpath "$REPO/tools/check_compat.py")" \
    "$(hostpath "$binary")" "$(hostpath "$REPO/mods")" "$(hostpath "$OUT")" "$(hostpath "$TABLE")"
# Do not keep the copy of reMarkable's program that was taken out of the image
if [ "$binary" = "$OUT/xochitl" ]; then rm -f -- "$OUT/xochitl"; fi

echo "--- applying each mod"
status=0
in_qmldiff '
    failed=0
    for mod in /work/mods/*.qmd; do
        name=$(basename "$mod")
        result=$($Q apply-diffs --hashtab /hashtab --version '"$VERSION"' /work/qmlroot "/tmp/out-$name" "$mod" 2>&1) || true
        if echo "$result" | grep -q "1 diff(s) applied"; then echo "  $name: applies"
        else echo "  $name: FAILS"; failed=1; echo "$result" | grep -v "^Reading" | head -n 4 | cut -c1-200; fi
    done
    exit $failed' \
    -v "$(hostpath "$OUT"):/work" -v "$(hostpath "$TABLE"):/hashtab:ro" || status=$?

echo
echo "Results are in ${OUT#"$REPO"/}. It holds reMarkable's code: do not share it."
echo "'Applies' does not prove the screens work. Test on a tablet before adding the version."
exit $status
