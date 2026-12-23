# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""The vendor pictures of the LC1020E firmware source: descriptor label, format, size and pixels.
Run from the clone's firmware/ folder (reads src/rodata_0*.s and assets/vendor/)."""
import glob, os, re, struct

# (the vendor values: the .else branch of our packed pictures' descriptors, the .ifndef OWN branch of their data)
DESC = re.compile(r'^(d_[0-9a-f]{8}):\n(?:\.ifdef OWN\n(?:(?!\.endif|d_).*\n)*?\.else\n|\.ifndef OWN\n)?\t\.word 0x([0-9a-f]{8})\t+@ cf (\d+), (\d+) x (\d+)\n'
                  r'\t\.word (\d+|0x[0-9a-f]+)\t+@ size(?: \d+)?\n\t\.word (d_\S+)', re.M)
INC = re.compile(r'^(d_[0-9a-f]{8}):.*\n(?:\.ifndef OWN.*\n)?\t\.incbin "([^"]+)"(?:, (\d+))?(?:, (\d+))?', re.M)


def load():
    desc, inc = [], {}
    for f in sorted(glob.glob('src/rodata_0*.s')):
        t = open(f).read()
        for m in DESC.finditer(t):
            desc.append(dict(file=f, label=m.group(1), hdr=m.group(2), cf=int(m.group(3)), w=int(m.group(4)), h=int(m.group(5)),
                             size=int(m.group(6), 0), data=m.group(7)))
        for m in INC.finditer(t):
            inc[m.group(1)] = dict(bin=m.group(2), off=int(m.group(3) or 0), len=int(m.group(4)) if m.group(4) else None)
    for d in desc:
        i = inc.get(d['data'])
        d['inc'] = i
        if i:
            raw = open(i['bin'], 'rb').read()
            avail = i['len'] if i['len'] is not None else len(raw) - i['off']
            d['avail'] = avail
            d['bytes'] = raw[i['off']:i['off'] + d['size']] if avail >= d['size'] else None
        else:
            d['avail'], d['bytes'] = 0, None
    return desc


def decode(d):
    """RGBA rows of a cf 9 / 10 picture (palette entries B G R A)."""
    bpp = {9: 4, 10: 8}[d['cf']]
    n = 1 << bpp
    b = d['bytes']
    pal = [struct.unpack_from('<BBBB', b, 4 * i) for i in range(n)]
    px = b[4 * n:]
    stride = (d['w'] * bpp + 7) // 8
    rows = []
    for y in range(d['h']):
        r = []
        for x in range(d['w']):
            if bpp == 8:
                k = px[y * stride + x]
            else:
                v = px[y * stride + x // 2]
                k = v >> 4 if x % 2 == 0 else v & 15
            B, G, R, A = pal[k]
            r.append((R, G, B, A))
        rows.append(r)
    return rows
