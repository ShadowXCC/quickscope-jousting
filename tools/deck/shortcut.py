#!/usr/bin/env python3
"""Find a non-Steam library entry's appid on a Steam Deck (tools/deck_check.sh, v0.18.1).

Steam keeps non-Steam entries in userdata/<account>/config/shortcuts.vdf, a binary key-value
file. This reads it and prints the unsigned 32-bit appid of the entry whose Exe is the given
path, or nothing. It never writes: Steam owns that file and rewrites it from memory.

    python3 -I shortcut.py "/home/deck/QuickscopeJousting/Quickscope Jousting"

The id `steam steam://rungameid/<id>` wants is (appid << 32) | 0x02000000; deck_check works it
out from what this prints.
"""
import glob
import os
import struct
import sys


def parse(data, at=0):
    """One map of binary VDF from `at`: returns (dict, position after its end byte)."""
    out = {}
    while at < len(data):
        kind = data[at]
        at += 1
        if kind == 0x08:
            return out, at
        end = data.index(b"\x00", at)
        key = data[at:end].decode("utf-8", "replace")
        at = end + 1
        if kind == 0x00:
            out[key], at = parse(data, at)
        elif kind == 0x01:
            end = data.index(b"\x00", at)
            out[key] = data[at:end].decode("utf-8", "replace")
            at = end + 1
        elif kind == 0x02:
            out[key] = struct.unpack_from("<I", data, at)[0]
            at += 4
        elif kind == 0x07:
            out[key] = struct.unpack_from("<Q", data, at)[0]
            at += 8
        else:
            raise ValueError("unknown field type %#x at %d" % (kind, at - 1))
    return out, at


def main():
    if len(sys.argv) != 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    want = os.path.realpath(sys.argv[1])
    files = glob.glob(os.path.expanduser("~/.local/share/Steam/userdata/*/config/shortcuts.vdf"))
    # The most recently written first: the account signed in now.
    for path in sorted(files, key=os.path.getmtime, reverse=True):
        with open(path, "rb") as f:
            root, _ = parse(f.read())
        for entry in root.get("shortcuts", {}).values():
            exe = entry.get("Exe", entry.get("exe", "")).strip('"')
            if exe and os.path.realpath(exe) == want and "appid" in entry:
                print(entry["appid"])
                return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
