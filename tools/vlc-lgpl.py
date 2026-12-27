"""Takes the only GPL code out of VLCKit: python3 tools/vlc-lgpl.py TVVLCKit.framework/TVVLCKit

VideoLAN builds VLCKit under the LGPL 2.1, but the libzvbi in it comes with packet-830.c, which is under the GPL 2 alone.
That can't go together with AetherEngine's LGPL 3. This replaces its four functions with "return 0", so nothing of that
file is left in Thor. They read a station's clock and recording times from teletext, and libzvbi takes 0 for "not there".
FFmpegBuild does the same for AetherEngine's copy of libzvbi.

Stops with an error when it doesn't find exactly what it expects, such as after an update of VLCKit. Then look again at
which files of libzvbi are under the GPL, and at tools/sources.sh for its source.
"""
import struct
import sys

NAMES = {f"_vbi_decode_teletext_{name}" for name in ("8301_cni", "8301_local_time", "8302_cni", "8302_pdc")}
# Other GPL parts of libzvbi, which VLCKit doesn't have today.
ABSENT = {"_vbi_export_class_vtx", "_vbi_pil_to_time", "_vbi_pil_validity_window", "_vbi_pil_is_valid_date", "_vbi_pil_lto_to_time"}
RETURN_0 = struct.pack("<II", 0x52800000, 0xD65F03C0)  # mov w0, #0; ret
TRAP = struct.pack("<I", 0)  # udf #0


def main(path):
    data = bytearray(open(path, "rb").read())
    magic, cpu, _, _, commands, _, _, _ = struct.unpack_from("<8I", data, 0)
    if magic != 0xFEEDFACF or cpu != 0x0100000C:
        sys.exit("error: not a 64-bit ARM library")
    sections, symbols, at = [], {}, 32
    for _ in range(commands):
        command, size = struct.unpack_from("<2I", data, at)
        if command == 0x19:  # LC_SEGMENT_64
            for i in range(struct.unpack_from("<I", data, at + 64)[0]):
                section = at + 72 + i * 80
                start, length, offset = struct.unpack_from("<QQI", data, section + 32)
                sections.append((start, length, offset, data[section:section + 16].rstrip(b"\0").decode()))
        elif command == 2:  # LC_SYMTAB
            table, count, strings, _ = struct.unpack_from("<4I", data, at + 8)
            for i in range(count):
                name, kind, number, _, value = struct.unpack_from("<IBBHQ", data, table + i * 16)
                if kind & 0xE0 == 0 and kind & 0x0E == 0x0E:  # Defined in a section, and not for debugging.
                    end = data.index(0, strings + name)
                    symbols.setdefault(data[strings + name:end].decode(), (value, number))
        at += size

    if ABSENT & symbols.keys() or not NAMES <= symbols.keys():
        sys.exit(f"error: this VLCKit is a different one. Found {sorted((ABSENT | NAMES) & symbols.keys())}")
    if extra := {s for s in symbols if s.startswith("_vbi_decode_teletext_830")} - NAMES:
        sys.exit(f"error: more parts of packet-830.c: {sorted(extra)}")
    starts = sorted({value for value, _ in symbols.values()})
    for name in sorted(NAMES):
        value, number = symbols[name]
        start, length, offset, section = sections[number - 1]
        after = next((s for s in starts if s > value), start + length)
        size = min(after, start + length) - value
        if section != "__text" or size % 4 or not 8 <= size <= 2000:
            sys.exit(f"error: {name} doesn't look like a function: {section}, {size} bytes")
        place = offset + value - start
        data[place:place + size] = RETURN_0 + TRAP * (size // 4 - 2)
        print(f"{name[1:]}: {size} bytes replaced")
    open(path, "wb").write(data)


main(sys.argv[1])
