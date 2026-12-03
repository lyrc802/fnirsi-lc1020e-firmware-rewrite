# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""The start-up splash "Reactance" (owner's board Splash C, 640 x 480 halved to the 320 x 240 panel).

Run in the clone's firmware/ folder: ../venv/bin/python -I <this> [--png out.png]
Writes assets/own/splash.bin for own/logo.s:
  +0  x0, y0, x1, y1 (u16): the panel window of the picture (inclusive)
  +8  number of pixels (u32)
  +12 16 colours, RGB565 (u16); colour 0 = the background (the whole panel is filled with it first)
  +44 run-length data: per byte, high nibble = colour, low nibble n: n < 15 = a run of n + 1
      pixels, n = 15 = a run of 16 + the next byte; rows top to bottom, each left to right."""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw, ImageFont
import gen_pics as g

W, H, SS = 320, 240, 4
BG = (0x0A, 0x14, 0x24)
TXT, BLUE, MUTED = (0xEE, 0xF6, 0xFF), (0x5C, 0xB8, 0xFF), (0x9D, 0xB3, 0xCC)


def draw():
    big = Image.new('RGB', (W * SS, H * SS), BG)
    d = ImageDraw.Draw(big)
    fb = ImageFont.truetype(g.BOLD, 44 * SS)
    a, b = 'React', 'ance'
    wa, wb = fb.getlength(a), fb.getlength(b)
    sp = 1 * SS                                   # letter spacing 1 px (board: 2 px at 640)
    total = wa + wb + sp * (len(a + b) - 1)
    x = (W * SS - total) / 2
    ybase = 104 * SS
    for i, ch in enumerate(a + b):
        d.text((x, ybase), ch, font=fb, fill=TXT if i < len(a) else BLUE, anchor='ls')
        x += fb.getlength(ch) + sp
    # the sine wave: 180 x 24, two periods, under the word (board: 360 x 48)
    import math
    x0, x1, yc, amp = (W - 180) / 2, (W + 180) / 2, 124, 9
    pts = [((x0 + (x1 - x0) * k / 400) * SS, (yc - amp * math.sin(2 * math.pi * 2 * k / 400)) * SS) for k in range(401)]
    d.line(pts, fill=BLUE, width=round(1.75 * SS), joint='curve')
    r = 1.75 * SS / 2
    for px, py in (pts[0], pts[-1]):
        d.ellipse((px - r, py - r, px + r, py + r), fill=BLUE)
    fs = ImageFont.truetype(g.SEMI, 12 * SS)        # FOR THE LC1020E, letter spacing 3 px
    s = 'FOR THE LC1020E'
    sp = 3 * SS
    total = sum(fs.getlength(c) for c in s) + sp * (len(s) - 1)
    x = (W * SS - total) / 2
    for c in s:
        d.text((x, 152 * SS), c, font=fs, fill=MUTED, anchor='ls')
        x += fs.getlength(c) + sp
    fv = ImageFont.truetype(g.SEMI, 12 * SS)        # the footer (owner 2026-12-02): version + author,
    d.text((W * SS / 2, (H - 27) * SS), 'v1.00 · by lyrc802 using Claude', font=fv, fill=TXT, anchor='ms')
    ff = ImageFont.truetype(g.MED, 10 * SS)         # then the credit, as small as before
    d.text((W * SS / 2, (H - 12) * SS), 'based on the zombu4 rewrite', font=ff, fill=MUTED, anchor='ms')
    return big.resize((W, H), Image.LANCZOS)


def rgb565(c):
    return (c[0] >> 3) << 11 | (c[1] >> 2) << 5 | c[2] >> 3


def encode(im):
    q = im.quantize(colors=16, method=Image.Quantize.MEDIANCUT)
    pal = q.getpalette()[:48]
    cols = [tuple(pal[3 * i:3 * i + 3]) for i in range(16)]
    px = list(q.getdata())
    # colour 0 = the background (the most common index)
    bgi = max(range(16), key=px.count)
    order = [bgi] + [i for i in range(16) if i != bgi]
    remap = {o: n for n, o in enumerate(order)}
    px = [remap[p] for p in px]
    cols = [BG] + [cols[o] for o in order[1:]]
    # the window: the rows and columns that hold anything but the background
    rows = [y for y in range(H) if any(px[y * W + x] for x in range(W))]
    colz = [x for x in range(W) if any(px[y * W + x] for y in range(H))]
    x0, x1, y0, y1 = colz[0], colz[-1], rows[0], rows[-1]
    data = bytearray()
    seq = [px[y * W + x] for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)]
    i = 0
    while i < len(seq):
        c, n = seq[i], 1
        while i + n < len(seq) and seq[i + n] == c and n < 16 + 255:
            n += 1
        if n <= 15:
            data.append(c << 4 | (n - 1))
        else:
            data += bytes((c << 4 | 15, n - 16))
        i += n
    head = struct.pack('<4HI', x0, y0, x1, y1, len(seq)) + b''.join(struct.pack('<H', rgb565(c)) for c in cols)
    return head + bytes(data), (x0, y0, x1, y1)


def main():
    im = draw()
    blob, box = encode(im)
    os.makedirs('assets/own', exist_ok=True)
    open('assets/own/splash.bin', 'wb').write(blob)
    print('splash', box, len(blob), 'bytes')
    if len(sys.argv) > 2 and sys.argv[1] == '--png':
        im.save(sys.argv[2])


if __name__ == '__main__':
    main()
