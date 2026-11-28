"""Put together the easy installer download.

Usage: make_easy_zip.py SOURCE_DIR RELEASE_ARCHIVE OUTPUT_ZIP

RELEASE_ARCHIVE.sha256 must be next to RELEASE_ARCHIVE, and the uninstaller is
taken from ../tablet/uninstall.sh. Line endings are set to
suit the system each file is for, and the macOS files are marked as programs.
"""
import sys
import time
import zipfile
from pathlib import Path

source, release, output = (Path(argument) for argument in sys.argv[1:4])
FOLDER = "rm2-companion-easy"
WINDOWS = {".bat", ".ps1", ".txt"}
PROGRAMS = {".sh", ".command"}


def add(archive, name, data, mode=0o644):
    entry = zipfile.ZipInfo(f"{FOLDER}/{name}", date_time=time.localtime()[:6])
    entry.create_system = 3  # Unix, so that the file mode is honoured
    entry.external_attr = (0o100000 | mode) << 16
    entry.compress_type = zipfile.ZIP_DEFLATED
    archive.writestr(entry, data)


with zipfile.ZipFile(output, "w") as archive:
    for file in sorted(p for p in source.rglob("*") if p.is_file()):
        suffix = file.suffix.lower()
        if suffix not in WINDOWS | PROGRAMS:
            continue  # nothing else belongs in the download
        data = file.read_bytes().replace(b"\r\n", b"\n")
        if suffix in WINDOWS:
            data = data.replace(b"\n", b"\r\n")
        add(archive, file.relative_to(source).as_posix(), data, 0o755 if suffix in PROGRAMS else 0o644)
    uninstaller = Path(__file__).resolve().parent.parent / "tablet" / "uninstall.sh"
    add(archive, "files/uninstall.sh", uninstaller.read_bytes().replace(b"\r\n", b"\n"), 0o755)
    add(archive, "files/rm2-companion.tar.gz", release.read_bytes())
    add(archive, "files/rm2-companion.tar.gz.sha256", Path(f"{release}.sha256").read_bytes())

print(f"{output.name}: {len(zipfile.ZipFile(output).namelist())} files")
