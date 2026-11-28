#!/usr/bin/env bash
# Put together the archive that owners copy to the tablet.
# Run build-helper.sh first.
#
# Usage: make-release.sh
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
OUT="$REPO/release/rm2-companion"
for f in helper/out/aihelper helper/out/THIRD-PARTY-LICENSES.txt; do
    [ -s "$REPO/$f" ] || { echo "$f is missing: run tools/build-helper.sh first" >&2; exit 1; }
done
if [ -e "$REPO/release" ]; then
    echo "The release folder already exists. Move or delete it, then run this again." >&2
    exit 1
fi

mkdir -p "$OUT/bin" "$OUT/mods" "$OUT/scripts/post-start" "$OUT/scripts/pre-stock" "$OUT/autostart" "$OUT/LICENSES"
cp "$REPO/tablet/install.sh" "$REPO/tablet/uninstall.sh" "$REPO/versions.txt" "$REPO/LICENSE" "$REPO/CREDITS.md" "$REPO/README.md" "$OUT/"
cp "$REPO/helper/out/aihelper" "$OUT/bin/"
cp "$REPO/helper/out/THIRD-PARTY-LICENSES.txt" "$OUT/"
cp "$REPO"/mods/*.qmd "$OUT/mods/"
cp "$REPO/tablet/post-start/ai-helper.sh" "$OUT/scripts/post-start/"
cp "$REPO/tablet/pre-stock/ai-helper.sh" "$OUT/scripts/pre-stock/"
cp "$REPO"/tablet/autostart/* "$OUT/autostart/"
cp "$REPO"/LICENSES/* "$OUT/LICENSES/"
# A Windows checkout may have added carriage returns, which break scripts
if grep -r -l $'\r' "$OUT" --include='*.sh' --include='*.qmd' --include='*.txt' --include='*.service' --include='*.timer' >/dev/null; then
    echo "Some files have Windows line endings. Check them out with Unix line endings." >&2
    exit 1
fi
(cd "$OUT" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum >SHA256SUMS)
# Do not record the builder's user name in the archive
tar -C "$REPO/release" --owner=0 --group=0 --numeric-owner -czf "$REPO/release/rm2-companion.tar.gz" rm2-companion
(cd "$REPO/release" && sha256sum rm2-companion.tar.gz | tee rm2-companion.tar.gz.sha256)
# The same release wrapped in a double-click installer
PYTHON=${PYTHON:-$(command -v python3 || command -v python)}
(cd "$REPO" && "$PYTHON" tools/make_easy_zip.py easy-install release/rm2-companion.tar.gz release/rm2-companion-easy.zip)
(cd "$REPO/release" && sha256sum rm2-companion-easy.zip | tee rm2-companion-easy.zip.sha256)
