# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""The letters of the big reading's words OVER / SHORT (owner 2026-12-02; was "0L") and the ">" of a Q floor: one 28 x 47
picture each, drawn as gen_pics.digit draws the digits, 16 colours (cf 9).

Run in the clone's firmware/ folder: ../venv/bin/python -I <this> [--sheet out.png]
Writes assets/own/pic/let_<letter>.bin (palette + pixels) for own/fmt.s (own_let_imgs)."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw
import gen_pics as g

LETTERS, W, H = 'ORSHT>', 28, 47


def letter(c):
    """As gen_pics.digit, but every letter the full height (h - 1), a wide one narrowed to w - 2."""
    f = g.font(g.MONO, 66)
    tmp = Image.new('RGBA', (120, 120), g.CLEAR)
    ImageDraw.Draw(tmp).text((10, 0), c, font=f, fill=g.rgba(g.TEXT))
    gl = tmp.crop(tmp.getbbox())
    if c == '>':                        # its own shape, 24 wide, in the middle of the digits
        gl = gl.resize((24, round(gl.height * 24 / gl.width)), Image.LANCZOS)
        im = Image.new('RGBA', (W, H), g.CLEAR)
        im.alpha_composite(gl, ((W - 24) // 2, (H - gl.height) // 2))
        return im
    sc = (H - 1) / gl.height
    gl = gl.resize((min(W - 2, round(gl.width * sc)), H - 1), Image.LANCZOS)
    im = Image.new('RGBA', (W, H), g.CLEAR)
    im.alpha_composite(gl, ((W - gl.width) // 2, H - gl.height))
    return im


def main():
    ims = []
    for c in LETTERS:
        im = letter(c)
        b = g.encode(im, 9)
        assert len(b) == 64 + (W + 1) // 2 * H, (c, len(b))
        open('assets/own/pic/let_%s.bin' % {'>': 'gt'}.get(c, c), 'wb').write(b)
        ims.append(im)
    if len(sys.argv) > 2 and sys.argv[1] == '--sheet':
        s = Image.new('RGBA', (W * len(ims) * 3, H * 3), g.rgba(g.BG))
        for i, im in enumerate(ims):
            s.alpha_composite(im.resize((W * 3, H * 3), Image.NEAREST), (i * W * 3, 0))
        s.save(sys.argv[2])
    print(len(ims), 'letters')


if __name__ == '__main__':
    main()
