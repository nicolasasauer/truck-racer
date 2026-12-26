#!/usr/bin/env python3
"""Baut die Bluetooth-Klasse in Godots Android-Vorlage ein (ohne Android-SDK).
   bt_template.py vorlage.apk classes.dex ziel.apk
Ergänzt classes2.dex und trägt die Bluetooth-Rechte ins binäre Manifest ein. BLUETOOTH_SCAN
bekommt 'neverForLocation', sonst verlangt Android zusätzlich den Standort."""
import struct, sys, zipfile
RES_FLAGS = 0x01010644  # android:usesPermissionFlags
PERMS = [("BLUETOOTH_SCAN", True), ("BLUETOOTH_CONNECT", False), ("BLUETOOTH_ADVERTISE", False)]

def pool_read(b):
    _, hs, size, n, ns, flags, start, _ = struct.unpack_from('<HHIIIIII', b, 0)
    assert ns == 0, 'Formatierte Texte nicht unterstützt'
    out = []
    for i in range(n):
        p = start + struct.unpack_from('<I', b, hs + 4 * i)[0]
        if flags & 256:
            def ln(p):
                v = b[p]
                return ((v & 127) << 8 | b[p + 1], p + 2) if v & 128 else (v, p + 1)
            _, p = ln(p); l, p = ln(p); out.append(b[p:p + l].decode('utf-8'))
        else:
            l = struct.unpack_from('<H', b, p)[0]; p += 2
            if l & 0x8000:
                l = (l & 0x7fff) << 16 | struct.unpack_from('<H', b, p)[0]; p += 2
            out.append(b[p:p + 2 * l].decode('utf-16-le'))
    return out

def pool_write(strings):
    data = b''; offs = []
    for s in strings:
        offs.append(len(data)); e = s.encode('utf-16-le')
        data += struct.pack('<H', len(e) // 2) + e + b'\0\0'
    data += b'\0' * (-len(data) % 4)
    start = 28 + 4 * len(strings)
    return struct.pack('<HHIIIIII', 1, 28, start + len(data), len(strings), 0, 0, start, 0) + struct.pack('<%dI' % len(offs), *offs) + data

def patch(x):
    assert struct.unpack_from('<HH', x, 0) == (3, 8)
    chunks = []; p = 8
    while p < len(x):
        size = struct.unpack_from('<I', x, p + 4)[0]; chunks.append(bytearray(x[p:p + size])); p += size
    strings = pool_read(bytes(chunks[0])); rm = chunks[1]
    assert struct.unpack_from('<H', rm, 0)[0] == 0x180
    ids = list(struct.unpack_from('<%dI' % ((len(rm) - 8) // 4), rm, 8))
    at = len(ids); strings.insert(at, 'usesPermissionFlags'); ids.append(RES_FLAGS)
    fix = lambda v: v if v == 0xffffffff or v < at else v + 1
    def sidx(s):
        if s not in strings: strings.append(s)
        return strings.index(s)
    ns = None
    for c in chunks[2:]:
        t = struct.unpack_from('<H', c, 0)[0]
        idx = [12, 16, 20]                      # Kommentar, ns/prefix, name/uri
        if t == 0x102:
            astart, asize, n = struct.unpack_from('<HHH', c, 24)
            for i in range(n):
                q = 16 + astart + i * asize
                idx += [q, q + 4, q + 8]
                if c[q + 15] == 3: idx.append(q + 16)
        elif t == 0x104: idx = [12, 16] + ([24] if c[23] == 3 else [])
        for q in idx: struct.pack_into('<I', c, q, fix(struct.unpack_from('<I', c, q)[0]))
    ns = strings.index('http://schemas.android.com/apk/res/android')
    name = next(i for i, r in enumerate(ids) if r == 0x01010003)
    NO = 0xffffffff; tag = sidx('uses-permission'); new = []
    for perm, flag in PERMS:
        v = sidx('android.permission.' + perm)
        attrs = [(ns, name, v, 8 | 3 << 24, v)]
        if flag: attrs.append((ns, at, NO, 8 | 0x11 << 24, 0x10000))
        body = b''.join(struct.pack('<IIIII', *a) for a in attrs)
        new.append(struct.pack('<HHIII', 0x102, 16, 36 + len(body), 1, NO) + struct.pack('<IIHHHHHH', NO, tag, 20, 20, len(attrs), 0, 0, 0) + body)
        new.append(struct.pack('<HHIII', 0x103, 16, 24, 1, NO) + struct.pack('<II', NO, tag))
    pos = next(i for i, c in enumerate(chunks) if i > 1 and struct.unpack_from('<H', c, 0)[0] == 0x102 and strings[struct.unpack_from('<I', c, 20)[0]] == 'application')
    body = [pool_write(strings), struct.pack('<HHI', 0x180, 8, 8 + 4 * len(ids)) + struct.pack('<%dI' % len(ids), *ids)] + chunks[2:pos] + new + chunks[pos:]
    body = b''.join(bytes(c) for c in body)
    return struct.pack('<HHI', 3, 8, 8 + len(body)) + body

src, dex, dst = sys.argv[1:4]
with zipfile.ZipFile(src) as a, zipfile.ZipFile(dst, 'w') as z:
    for i in a.infolist():
        d = a.read(i)
        z.writestr(i, patch(d) if i.filename == 'AndroidManifest.xml' else d, compress_type=i.compress_type)
    assert 'classes2.dex' not in a.namelist()
    z.write(dex, 'classes2.dex', zipfile.ZIP_DEFLATED)
print('Vorlage mit Bluetooth:', dst)
