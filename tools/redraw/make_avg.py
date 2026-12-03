# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""Builds assets/own/speed_avg.bin: the AVG speed icon (48x23, LVGL cf 9: 16 BGRA palette + 4-bit indices),
the FAST icon's box with its text replaced by AVG in the meter's 18 px font (2 bpp)."""
import struct, sys, zlib
REPO, OUT, PNG = sys.argv[1], sys.argv[2], sys.argv[3]
b = open(REPO + '/firmware/build/own/APP_OWN.bin', 'rb').read(); B = 0x08006000
def u(a): return struct.unpack_from('<I', b, a - B)[0]
def icon(d):
    data = u(d + 8); pal = [b[data - B + 4*i:data - B + 4*i + 4] for i in range(16)]
    px = data - B + 64
    idx = [[(b[px + (y*48 + x)//2] >> 4) if x % 2 == 0 else b[px + (y*48 + x)//2] & 15 for x in range(48)] for y in range(23)]
    return pal, idx
SYMS = {l.split()[2]: int(l.split()[0], 16) for l in __import__('subprocess').run(['arm-none-eabi-nm', REPO + '/firmware/build/own/app_own.elf'], capture_output=True, text=True).stdout.splitlines() if len(l.split()) == 3}
pal, idx = icon(SYMS['d_08040c9c'])                      # FAST
gray = [p[0] for p in pal]                               # B = G = R
# the box: text pixels are the bright ones inside; the background is the most common inner index
inner = [idx[y][x] for y in range(4, 19) for x in range(4, 44)]
bg = max(set(inner), key=inner.count)
for y in range(3, 20):
    for x in range(3, 45):
        if gray[idx[y][x]] > gray[bg] + 40:
            idx[y][x] = bg
# the text
V = REPO + '/firmware/assets/vendor/'
CMAP = bytes([0x0A, 0]) + open(V + '0802c702.bin', 'rb').read()
G = open(V + '0802c2a4.bin', 'rb').read(); BM = open(V + '0802afd8.bin', 'rb').read()
gid = {}
for i in range(1, 6):
    st, ln, g0 = struct.unpack('<IHH', CMAP[i*20:i*20 + 8])
    for k in range(ln): gid[chr(st + k)] = g0 + k
def glyph(c):
    e = G[gid[c]*8:gid[c]*8 + 8]; w0 = struct.unpack('<I', e[:4])[0]
    bw, bh = e[4], e[5]; ox, oy = struct.unpack('bb', e[6:8]); bi = w0 & 0xFFFFF
    bits = ''.join(f'{x:08b}' for x in BM[bi:bi + (bw*bh*2 + 7)//8])
    return (w0 >> 20)/16, bw, bh, ox, oy, [[int(bits[(y*bw + x)*2:(y*bw + x)*2 + 2], 2) for x in range(bw)] for y in range(bh)]
text = 'AVG'
gl = [glyph(c) for c in text]
SP = 1                                                   # one extra pixel between letters (the icons' letters are wide)
total = sum(g[0] for g in gl) + SP*(len(text) - 1)
x0 = round((48 - total)/2); top = 5                      # 12-px capitals, centered in the 23-px box
pen = x0
white = max(gray)
for adv, bw, bh, ox, oy, rows in gl:
    for y in range(bh):
        for x in range(bw):
            a = rows[y][x]
            if a:
                g = gray[bg] + (white - gray[bg])*a/3
                X, Y = int(pen) + ox + x, top + (12 - bh - oy) + y
                for d in range(2 if True else 1):        # double-width stroke: bolder, like the vendor icons
                    if 0 <= X + d < 48:
                        cur = gray[idx[Y][X + d]]
                        if g > cur:
                            idx[Y][X + d] = min(range(16), key=lambda i: abs(gray[i] - g) + (999 if pal[i][3] != 255 else 0))
    pen += adv + SP
out = b''.join(pal) + bytes((idx[y][x] << 4) | idx[y][x + 1] for y in range(23) for x in range(0, 48, 2))
assert len(out) == 616
open(OUT, 'wb').write(out)
# preview: SLOW, MEDIUM, FAST, AVG at x5 on dark gray
icons = [icon(SYMS[n]) for n in ('d_08040f10', 'd_08041184', 'd_08040c9c')] + [(pal, idx)]
Z = 5; W = 52*4
rows = []
for y in range(23*Z):
    r = bytearray(b'\0')
    for x in range(W*Z):
        X, Y = x//Z, y//Z; k = X//52; xx = X - k*52
        if xx < 48:
            p = icons[k][0][icons[k][1][Y][xx]]; a = p[3]; v = (p[0]*a + 40*(255 - a))//255
            r += bytes([v, v, v])
        else:
            r += b'\0\0\0'
    rows.append(bytes(r))
def ch(t, d): c = struct.pack('>I', len(d)) + t + d; return c + struct.pack('>I', zlib.crc32(t + d))
open(PNG, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', W*Z, 23*Z, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(b''.join(rows))) + ch(b'IEND', b''))
