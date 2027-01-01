#!/usr/bin/env python3
# Turns a 16x32 PSF2 console font into schrift.h for tafel.c
#   zcat /usr/share/consolefonts/Lat15-Terminus32x16.psf.gz > schrift.psf && python3 font.py schrift.psf > schrift.h
import struct, sys
d = open(sys.argv[1], "rb").read()
magic, ver, hdr, flags, n, size, h, w = struct.unpack("<8I", d[:32])
if magic != 0x864AB572 or (w, h) != (16, 32) or not flags & 1:
    sys.exit("need a 16x32 PSF2 font with a unicode table")
glyphs = [d[hdr + i * size:hdr + (i + 1) * size] for i in range(n)]
uni = {}
for i, e in enumerate(d[hdr + n * size:].split(b"\xff")[:n]):
    for c in e.split(b"\xfe")[0].decode("utf-8", "ignore"):
        uni.setdefault(c, i)
want = [c for c in [chr(x) for x in range(32, 127)] + list("ÄÖÜäöüß") if c in uni]
print("#define GW 16\n#define GH 32\n#define GN %d" % len(want))
print("static const unsigned short gc[GN]={%s};" % ",".join(str(ord(c)) for c in want))
print("static const unsigned char gb[GN][64]={%s};" % ",".join("{%s}" % ",".join(map(str, glyphs[uni[c]])) for c in want))
