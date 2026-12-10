# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""The small MANUAL tag above the RANGE title (owner 2026-12-10): Chakra Petch SemiBold, about
8 px cap height, AUTO orange, 4 colours (cf 8: the same orange at 4 opacities).

Run in the clone's firmware/ folder: ../venv/bin/python -I <this> [--sheet out.png]
Writes assets/own/pic/manual.bin (palette + pixels) and prints its size for own/view.s (vw_mpic)."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw
import gen_pics as g

CAP, SS, ORANGE = 8, 8, (0xF5, 0xB5, 0x44)


def tag():
    """MANUAL drawn SS times larger, cut to its ink, scaled down to CAP rows: the alpha."""
    f = g.font(g.SEMI, CAP * SS * 1.45)
    big = Image.new('L', (CAP * SS * 12, CAP * SS * 3), 0)
    ImageDraw.Draw(big).text((SS, 0), 'MANUAL', font=f, fill=255)
    big = big.crop(big.getbbox())
    w = round(big.width * CAP / big.height)
    return big.resize((w, CAP), Image.LANCZOS)


def encode(a):
    """cf 8: 4 palette entries (B, G, R, A), then rows of 2-bit indexes, 4 a byte, left first."""
    out = bytearray()
    for i in range(4):
        out += bytes((ORANGE[2], ORANGE[1], ORANGE[0], i * 85))
    w, h = a.size
    px = [min(3, (v + 42) // 85) for v in a.getdata()]
    for y in range(h):
        row = px[y * w:(y + 1) * w] + [0] * 3
        for x in range(0, w, 4):
            out.append(row[x] << 6 | row[x + 1] << 4 | row[x + 2] << 2 | row[x + 3])
    return bytes(out)


def main():
    a = tag()
    b = encode(a)
    open('assets/own/pic/manual.bin', 'wb').write(b)
    w, h = a.size
    print('manual.bin: %d x %d, %d bytes, header 0x%08X' % (w, h, len(b), 8 | w << 10 | h << 21))
    if len(sys.argv) > 2 and sys.argv[1] == '--sheet':
        q = Image.new('L', a.size)
        q.putdata([min(3, (v + 42) // 85) * 85 for v in a.getdata()])
        s = Image.new('RGBA', (w * 8 + 16, h * 8 + 16), g.rgba(g.BG))
        big = Image.new('RGBA', (w * 8, h * 8), ORANGE + (255,))
        big.putalpha(q.resize((w * 8, h * 8), Image.NEAREST))
        s.alpha_composite(big, (8, 8))
        s.save(sys.argv[2])


if __name__ == '__main__':
    main()
