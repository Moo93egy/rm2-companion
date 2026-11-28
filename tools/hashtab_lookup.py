"""Read a QMLDiff hashtab and search its strings.  Usage: hashtab_lookup.py HASHTAB REGEX"""
import re
import struct
import sys

raw = open(sys.argv[1], "rb").read()
pos = 8
(length,) = struct.unpack(">I", raw[pos:pos + 4])
pos += 4 + length
table = {}
while pos + 12 <= len(raw):
    (key, length) = struct.unpack(">QI", raw[pos:pos + 12])
    pos += 12
    table[key] = raw[pos:pos + length].decode("utf-8", "replace")
    pos += length
print(f"entries: {len(table)}, consumed {pos} of {len(raw)} bytes")
for value in sorted(v for v in table.values() if re.search(sys.argv[2], v)):
    print(" ", value)
