"""Find the interface files the mods change inside a copy of xochitl.

Usage: check_compat.py XOCHITL_BINARY MOD_DIR OUT_DIR [HASHTAB]

Writes the target QML files under OUT_DIR/qmlroot, copies of the mods whose
version line is set to the given software under OUT_DIR/mods, and reports which
names each mod relies on are missing. With a lookup table, it also reports
whether each file location is listed in it. The binary is only read, never run.
Needs Python 3.14 or later (compression.zstd). Set TARGET_VERSION in the
environment to the software version of the binary.
"""
import os
import re
import struct
import sys
from pathlib import Path

from compression import zstd

binary, mods, out = Path(sys.argv[1]).read_bytes(), Path(sys.argv[2]), Path(sys.argv[3])
version = os.environ["TARGET_VERSION"]


def sources():
    """Every QML file embedded in the binary, compressed or not."""
    for m in re.finditer(re.escape(b"\x28\xb5\x2f\xfd"), binary):
        try:
            yield zstd.ZstdDecompressor().decompress(binary[m.start():m.start() + 2_000_000])
        except zstd.ZstdError:
            continue
    for m in re.finditer(rb"(?=(import |pragma |// |/\*))", binary):
        start = m.start()
        size = struct.unpack(">I", binary[start - 4:start])[0] if start >= 4 else 0
        if 20 <= size <= 400_000:
            blob = binary[start:start + size]
            if b"\x00" not in blob:
                yield blob


def table_strings(path):
    """The names listed in a qmldiff lookup table."""
    raw = Path(path).read_bytes()
    (length,) = struct.unpack(">I", raw[8:12])
    pos, found = 12 + length, set()
    while pos + 12 <= len(raw):
        (_, length) = struct.unpack(">QI", raw[pos:pos + 12])
        pos += 12
        found.add(raw[pos:pos + length].decode("utf-8", "replace"))
        pos += length
    return found


# mod file -> (resource path it changes, text that identifies the file, names the mod relies on)
TARGETS = {
    "aiChat.qmd": ("qt/qml/xofm/libs/toolbar/qml/ToolbarItem.qml",
                   [r"(?m)^(Toolbar|FocusScope) \{", r"id: hideShowButton"],
                   [r"id: toolLayout", r"id: secondaryTools", r"function closeFoldout", r"penInput\.surfaceManager",
                    r"ArkControls\.ToolButton"]),
    "aiSettings.qmd": ("qml/device/view/settings/Settings.qml",
                       [r'objectName: "Settings"', r"settingsRepeater"],
                       [r"id: settingsSidebar", r"id: settingsColumn", r"property bool showLabels", r"property int _selectedPage",
                        r"ArkControls\.SidebarItem"]),
    "homeWidgets.qmd": ("qml/device/view/syncserviceexplorer/TreeExplorerView.qml",
                        [r"ExplorerHeader \{", r"ExplorerView \{", r"isSearchView"],
                        [r"id: explorerView", r"id: explorerHeader", r"movingEntities", r"loadingEntities", r"isInRoot\(\)",
                         r"currentFolderId", r"Values\.viewHorizontalMargin"]),
    "aiSleep.qmd": ("qt/qml/xofm/modules/sleepscreen/qml/default/sleep-window-opaque.qml",
                    [r"makeSleepScreenPath", r"errorPlaceholder"],
                    [r"contentItem: InputBlocker", r"id: errorPlaceholder", r"id: root"]),
}

listed = table_strings(sys.argv[4]) if len(sys.argv) > 4 else None
files = {}
for blob in sources():
    try:
        text = blob.decode("utf-8")
    except UnicodeDecodeError:
        continue
    if re.search(r"(?m)^\s*import Qt", text):
        files[text] = None
print(f"software {version}: {len(files)} interface files read")

(out / "mods").mkdir(parents=True, exist_ok=True)
for mod, (path, marks, needs) in TARGETS.items():
    matches = [t for t in files if all(re.search(p, t) for p in marks)]
    if len(matches) != 1:
        print(f"  {mod}: target file {'not found' if not matches else 'ambiguous'} ({len(matches)} matches)")
        continue
    target = out / "qmlroot" / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(matches[0], encoding="utf-8", newline="\n")
    missing = [p.replace("\\", "") for p in needs if not re.search(p, matches[0])]
    place = ""
    if listed is not None:
        place = "; location in lookup table: " + ("yes" if f"/{path}" in listed else "NO")
    print(f"  {mod}: target found; names missing: {', '.join(missing) if missing else 'none'}{place}")
    source = (mods / mod).read_text(encoding="utf-8")
    first = re.search(r"(?m)^VERSION ", source)
    assert first, f"{mod} has no VERSION line"
    head, rest = source[:first.start()], source[first.start():]
    rest = re.sub(r"(?m)^VERSION .*\n", "", rest)
    (out / "mods" / mod).write_text(f"{head}VERSION {version}\n{rest}", encoding="utf-8", newline="\n")
