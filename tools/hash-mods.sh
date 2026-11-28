#!/usr/bin/env bash
# Turn readable mods into the hashed copies kept in mods/, and set their VERSION
# lines from versions.txt.
#
# Usage: hash-mods.sh HASHTAB READABLE_MODS_DIR
set -euo pipefail
. "$(dirname "$0")/common.sh"
[ $# = 2 ] || { echo "usage: $0 HASHTAB READABLE_MODS_DIR" >&2; exit 2; }
[ -s "$1" ] || { echo "no lookup table at $1" >&2; exit 1; }

list=$(versions | sed 's/^/VERSION /')
mkdir -p "$REPO/build/hash" "$REPO/mods"
names=""
for source in "$2"/*.qmd; do
    name=$(basename "$source")
    awk -v list="$list" '/^VERSION / { if (!done) print list; done = 1; next } { print }
        END { if (!done) exit 1 }' "$source" >"$REPO/build/hash/$name" ||
        { echo "$name has no VERSION line" >&2; exit 1; }
    names="$names $name"
done

in_qmldiff "cd /work && \$Q hash-diffs /hashtab $names >/dev/null" \
    -v "$(hostpath "$1"):/hashtab:ro" -v "$(hostpath "$REPO/build/hash"):/work"

for name in $names; do
    grep -q '\[\[[0-9]' "$REPO/build/hash/$name" || { echo "$name was not hashed" >&2; exit 1; }
    cp "$REPO/build/hash/$name" "$REPO/mods/$name"
    echo "mods/$name"
done
