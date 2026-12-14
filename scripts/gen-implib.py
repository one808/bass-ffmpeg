#!/usr/bin/env python3
"""gen-implib.py <def> <out.lib> <dllname>

Generate a Microsoft-format import library from a .def file whose EXPORTS
entries are stdcall-decorated (name@n), for a DLL exporting UNDECORATED names
(the plugin is linked with --kill-at). This matches how MSVC import libraries
for stdcall functions with clean exports work:

  - symbols exposed to the linker:  name@n (with i386 "_") and __imp__name@n
  - DLL export lookup name:         name  (NameType IMPORT_OBJECT_NAME_UNDECORATE)

The output is an ar archive of short import objects (IMPORT_OBJECT_HEADER, see
winnt.h) with the standard big-endian linker member. The result is re-parsed
and verified before it is written.
"""
import struct
import sys

MACHINE_I386 = 0x14c
IMPORT_OBJECT_CODE = 0
IMPORT_OBJECT_NAME_UNDECORATE = 3


def parse_def(path):
    """Return [(symbol, lookup_name), ...] from the EXPORTS section."""
    exports = []
    in_exports = False
    for line in open(path, encoding="utf-8"):
        line = line.split(";")[0].strip()
        if not line:
            continue
        if not in_exports:
            if line.upper() == "EXPORTS":
                in_exports = True
            continue
        name = line.split()[0].split("=")[0]
        if "@" in name:  # stdcall decorated: name@n
            exports.append(("_" + name, name.split("@")[0]))
        else:
            exports.append((name, name))
    return exports


def short_import_member(sym, dll):
    data = sym.encode() + b"\0" + dll.encode() + b"\0"
    flags = IMPORT_OBJECT_CODE | (IMPORT_OBJECT_NAME_UNDECORATE << 2)
    hdr = struct.pack("<HHHHIIHH", 0, 0xFFFF, 0, MACHINE_I386, 0, len(data), 0, flags)
    return hdr + data


def ar_header(name, size):
    return (name.encode().ljust(16) + b"0".ljust(12) + b"0".ljust(6) + b"0".ljust(6)
            + b"644".ljust(8) + str(size).encode().ljust(10) + b"`\n")


def pad2(data):
    return data + (b"\n" if len(data) & 1 else b"")


def build_lib(exports, dll):
    members = []  # (name, body)
    for i, (sym, _) in enumerate(exports):
        members.append(("imp_%d" % i, short_import_member(sym, dll)))
    # first linker member (big-endian, MS spec): symbol index
    syms = []
    offs = []
    off = 8  # after "!<arch>\n"
    link_size = 4 + 8 * sum(2 for _ in exports)  # recomputed below
    # linker member size: 4 + 4*nsyms + names
    nsyms = sum(2 for _ in exports)
    names = b"".join(s.encode() + b"\0" for e in exports for s in (e[0], "__imp_" + e[0]))
    link_size = 4 + 4 * nsyms + len(names)
    off += 60 + link_size + (link_size & 1)
    for sym, _ in exports:
        for s in (sym, "__imp_" + sym):
            syms.append(s)
            offs.append(off)
        msize = len(short_import_member(sym, dll))
        off += 60 + msize + (msize & 1)
    link = struct.pack(">I", nsyms) + b"".join(struct.pack(">I", o) for o in offs) + names
    out = b"!<arch>\n" + ar_header("/", len(link)) + pad2(link)
    for name, body in members:
        out += ar_header(name, len(body)) + pad2(body)
    return out


def verify(blob, exports, dll):
    assert blob[:8] == b"!<arch>\n"
    off = 8
    seen = {}
    while off + 60 <= len(blob):
        hdr = blob[off:off + 60]
        size = int(hdr[48:58].decode().strip())
        body = blob[off + 60:off + 60 + size]
        if hdr[0:1] == b"/" and hdr[0:2] != b"//":  # linker member
            pass
        else:
            sig1, sig2, ver, mach, ts, sz, hint, flags = struct.unpack_from("<HHHHIIHH", body, 0)
            assert sig1 == 0 and sig2 == 0xFFFF, "bad short import signature"
            assert mach == MACHINE_I386, "bad machine"
            nametype = (flags >> 2) & 7
            parts = body[20:].split(b"\0")
            sym = parts[0].decode()
            gdll = parts[1].decode()
            name = sym.lstrip("?@_").split("@")[0] if nametype == IMPORT_OBJECT_NAME_UNDECORATE else sym
            seen[sym] = (name, gdll)
        off += 60 + size + (size & 1)
    for sym, lookup in exports:
        assert sym in seen, "missing member for %s" % sym
        name, gdll = seen[sym]
        assert name == lookup, "lookup mismatch for %s: %r != %r" % (sym, name, lookup)
        assert gdll == dll, "dll mismatch for %s: %r" % (sym, gdll)
    return sorted(seen)


def main():
    defpath, outpath, dll = sys.argv[1:4]
    exports = parse_def(defpath)
    assert exports, "no exports found in %s" % defpath
    blob = build_lib(exports, dll)
    syms = verify(blob, exports, dll)
    open(outpath, "wb").write(blob)
    print("gen-implib: %s -> %s (%d imports, %d bytes)" % (defpath, outpath, len(exports), len(blob)))
    for s in syms:
        print("  " + s)


if __name__ == "__main__":
    main()
