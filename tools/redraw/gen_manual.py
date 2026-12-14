# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""The small AUTO / MANUAL tags above the RANGE title (owner 2026-12-10) and the Circuit tags "IN CIRCUIT" / "OUT OF CIRCUIT" in the
upper right corner (v1.02.15; IN / OUT beside the AUTO / MANUAL tag in 1.02.14): Chakra Petch SemiBold,
8 px cap height (the Circuit tags 9 px), 4 colours (cf 8: one colour at 4 opacities). AUTO sky blue, MANUAL orange, Circuit green.

Run in the clone's firmware/ folder: ../venv/bin/python -I <this> [--sheet out.png]
Writes assets/own/pic/tag_<word>.bin (palette + pixels); prints the descriptor words for own/view.s
(vw_apic, vw_mpic, vw_inpic, vw_outpic)."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw
import gen_pics as g

CAP, SS = 8, 8
TAGS = {'auto': ('AUTO', (0x5C, 0xB8, 0xFF), CAP), 'manual': ('MANUAL', (0xF5, 0xB5, 0x44), CAP),
        'in': ('IN CIRCUIT', (0x7C, 0xD9, 0x92), 9), 'out': ('OUT OF CIRCUIT', (0x7C, 0xD9, 0x92), 9)}   # Circuit green (v1.02.15)


def tag(word, cap=CAP):
    """The word drawn SS times larger, cut to its ink, scaled down to `cap` rows: the alpha."""
    f = g.font(g.SEMI, cap * SS * 1.45)
    big = Image.new('L', (cap * SS * 16, cap * SS * 3), 0)
    ImageDraw.Draw(big).text((SS, 0), word, font=f, fill=255)
    big = big.crop(big.getbbox())
    w = round(big.width * cap / big.height)
    return big.resize((w, cap), Image.LANCZOS)


def encode(a, rgb):
    """cf 8: 4 palette entries (B, G, R, A), then rows of 2-bit indexes, 4 a byte, left first."""
    out = bytearray()
    for i in range(4):
        out += bytes((rgb[2], rgb[1], rgb[0], i * 85))
    w, h = a.size
    px = [min(3, (v + 42) // 85) for v in a.getdata()]
    for y in range(h):
        row = px[y * w:(y + 1) * w] + [0] * 3
        for x in range(0, w, 4):
            out.append(row[x] << 6 | row[x + 1] << 4 | row[x + 2] << 2 | row[x + 3])
    return bytes(out)


def main():
    sheet = []
    for key, (word, rgb, cap) in TAGS.items():
        a = tag(word, cap)
        b = encode(a, rgb)
        open('assets/own/pic/tag_%s.bin' % key, 'wb').write(b)
        w, h = a.size
        print('tag_%s.bin: %d x %d: .word 0x%08X, %d' % (key, w, h, 8 | w << 10 | h << 21, len(b)))
        q = Image.new('L', a.size)
        q.putdata([min(3, (v + 42) // 85) * 85 for v in a.getdata()])
        im = Image.new('RGBA', (w * 8, h * 8), rgb + (255,))
        im.putalpha(q.resize((w * 8, h * 8), Image.NEAREST))
        sheet.append(im)
    if len(sys.argv) > 2 and sys.argv[1] == '--sheet':
        s = Image.new('RGBA', (max(i.width for i in sheet) + 16, sum(i.height + 8 for i in sheet) + 8), g.rgba(g.BG))
        y = 8
        for im in sheet:
            s.alpha_composite(im, (8, y))
            y += im.height + 8
        s.save(sys.argv[2])


if __name__ == '__main__':
    main()
