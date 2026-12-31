"""Setzt eine neue Ramdisk in das vorhandene Android-Boot-Image v2 ein. Kernel, DTB und Befehlszeile bleiben."""
import hashlib, struct, sys
src, rd, out, limit = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
P = 4096
b = open(src, "rb").read(); r = open(rd, "rb").read()
u = lambda o: struct.unpack_from("<I", b, o)[0]
if b[:8] != b"ANDROID!" or u(40) != 2 or u(36) != P or u(24) or u(1632): sys.exit("FEHLER: unerwartetes Boot-Image")
if r[:2] != b"\x1f\x8b": sys.exit("FEHLER: Ramdisk nicht gepackt")
al = lambda n: (n + P - 1) // P * P
ks, rs, ds = u(8), u(16), u(1648)
k = b[P:P + ks]; o = P + al(ks) + al(rs); d = b[o:o + ds]
if k[:2] != b"\x1f\x8b" or d[:4] != b"\xd0\x0d\xfe\xed": sys.exit("FEHLER: Kernel oder Geraetebaum nicht erkannt")
def bid(*t):
    s = hashlib.sha1()
    for x in t: s.update(x); s.update(struct.pack("<I", len(x)))
    return s.digest() + b"\0" * 12
if bid(k, b[P + al(ks):P + al(ks) + rs], b"", b"", d) != b[576:608]: sys.exit("FEHLER: Pruefsumme des alten Images stimmt nicht")
h = bytearray(b[:P]); struct.pack_into("<I", h, 16, len(r)); h[576:608] = bid(k, r, b"", b"", d)
pad = lambda x: x + b"\0" * (-len(x) % P)
n = bytes(h) + pad(k) + pad(r) + pad(d)
if len(n) > limit: sys.exit("FEHLER: Image zu gross (%d von %d Byte)" % (len(n), limit))
open(out, "wb").write(n)
print("Boot-Image: %.1f MB, Ramdisk vorher %d Byte, jetzt %d Byte" % (len(n) / 1048576, rs, len(r)))
