# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""Our glyphs for the vendor fonts F1 (18 px), F2 (22 px), F3 (27 px digits), "Reactance" look.

Run in the clone's firmware/ folder after a build (reads the font tables of build/own/APP_OWN.bin):
    ../venv/bin/python -I <this> [--sheet out.png]
Every vendor character plus EXTRA; writes, per font, assets/own/font/<F>_bitmaps.bin (2 bpp, LVGL
plain format), <F>_glyphs.bin (glyph entries, 8 bytes per id, id 0 empty, ids 1.. in code order) and
<F>_codes.bin (the code offsets from the first code, u16, for one sparse range).
Cap height matched to the vendor's (H for F1/F2, 0 for F3) so the layout stays."""
import os, struct, sys, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw, ImageFont
import vfonts
from gen_pics import slant

FD = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'fonts')
FACE = {'F1': os.path.join(FD, 'chakrapetch_ChakraPetch-SemiBold.ttf'),
        'F2': os.path.join(FD, 'chakrapetch_ChakraPetch-SemiBold.ttf'),
        'F3': os.path.join(FD, 'sharetechmono_ShareTechMono-Regular.ttf')}
REF = {'F1': 'H', 'F2': 'H', 'F3': '0'}
SUBST = {0x00B5: 0x03BC}         # micro sign: Chakra Petch has only Greek mu
# characters the vendor fonts lack but the screens print (a missing one is drawn as a box):
# F2: the compare result "---"; F3: the deviation "+0.02", "---", "pF".
EXTRA = {'F1': '?\u2212\u03b8\u25b2\u25bc\u25c0\u25b6\u23fb\u00b1();\'', 'F2': '-+.:?/,', 'F3': ' +-pF'}   # '?': the reset dialog;
# θ, arrows and power: the Keys help pages (own/keys.s), the shapes drawn (SHAPES); '();': the
# calibration screens (own/ampui.s), like "'" and F2's ','
SHAPES = '\u25b2\u25bc\u25c0\u25b6\u23fb'


def render(ch, f):
    """(rows of alpha 0..3, box w, h, ofs_x, ofs_y, advance) of one character, LVGL conventions."""
    X, Y = 20, 60
    im = Image.new('L', (140, 100), 0)
    d = ImageDraw.Draw(im)
    if ch in SHAPES:             # key symbols: cap height, drawn at 4x and reduced
        cap = f.getbbox('H', anchor='ls')
        hh = cap[3] - cap[1]
        S = 4
        big = Image.new('L', (140 * S, 100 * S), 0)
        bd = ImageDraw.Draw(big)
        x0, y1, s = X * S, Y * S, hh * S
        if ch == '\u25b2':
            bd.polygon([(x0, y1), (x0 + s, y1), (x0 + s / 2, y1 - s)], fill=255)
        elif ch == '\u25bc':
            bd.polygon([(x0, y1 - s), (x0 + s, y1 - s), (x0 + s / 2, y1)], fill=255)
        elif ch == '\u25c0':
            bd.polygon([(x0 + s * 0.87, y1 - s), (x0 + s * 0.87, y1), (x0, y1 - s / 2)], fill=255)
        elif ch == '\u25b6':
            bd.polygon([(x0, y1 - s), (x0, y1), (x0 + s * 0.87, y1 - s / 2)], fill=255)
        else:                    # power: a ring open at the top and a bar
            w = max(S, round(s * 0.14))
            bd.arc((x0, y1 - s, x0 + s, y1), 300, 240, fill=255, width=w)
            bd.line((x0 + s / 2, y1 - s - w / 2, x0 + s / 2, y1 - s / 2), fill=255, width=w)
        im = big.resize((140, 100), Image.LANCZOS)
        adv = hh + 2
    elif ch == 'θ':           # theta: not in the faces, drawn (an O with a bar)
        o = Image.new('L', (140, 100), 0); od = ImageDraw.Draw(o)
        od.text((X, Y), 'O', font=f, fill=255, anchor='ls')
        l, t, r, b = o.getbbox()
        sw = max(1, round((r - l) * 0.16))
        d.ellipse((l, t, r - 1, b - 1), outline=255, width=sw)
        m = (t + b) // 2
        d.rectangle((l + sw, m - sw // 2, r - 1 - sw, m - sw // 2 + sw - 1), fill=255)
        adv = f.getlength('O')
    else:
        d.text((X, Y), ch, font=f, fill=255, anchor='ls')
        adv = f.getlength(ch)
        if ch == '\u03bc':
            slant(im, X, X + adv, Y)
    bb = im.getbbox()
    if not bb:
        return [], 0, 0, 0, 0, adv
    l, t, r, b = bb
    rows = [[round(im.getpixel((x, y)) / 85) for x in range(l, r)] for y in range(t, b)]
    return rows, r - l, b - t, l - X, Y - b, adv


def size_for(key, vend):
    ref = vend['glyphs'][vend['codes'][ord(REF[key])]]['h']
    for px in range(8, 80):
        f = ImageFont.truetype(FACE[key], px)
        if render(REF[key], f)[2] >= ref:
            return px, f
    raise ValueError(key)


def build(key, vend):
    px, f = size_for(key, vend)
    codes = sorted(set(vend['codes']) | {ord(c) for c in EXTRA[key]})
    bits, dsc = bytearray(), bytearray(8)          # glyph 0: none
    shown = []
    for c in codes:
        if c == 10:
            dsc += bytes(8); continue
        rows, w, h, ox, oy, adv = render(chr(SUBST.get(c, c)), f)
        if key == 'F3' and chr(c) in '0123456789.':   # vendor cells: digits 21 px, '.' 4.625
            adv = 4.625 if c == ord('.') else 21.0
            ox = round((adv - w) / 2)
        bmi = len(bits)
        acc, n = 0, 0
        for r in rows:
            for v in r:
                acc = (acc << 2) | v; n += 2
                if n == 8:
                    bits.append(acc); acc, n = 0, 0
        if n:
            bits.append(acc << (8 - n))
        a16 = min(4095, round(adv * 16))
        dsc += struct.pack('<IBBbb', bmi | (a16 << 20), w, h, ox, oy)
        shown.append((chr(c), rows, w, h, ox, oy, adv))
    ulist = b''.join(struct.pack('<H', c - codes[0]) for c in codes)
    return px, bytes(bits), bytes(dsc), shown, codes, ulist


def main():
    vend = vfonts.saved()
    os.makedirs('assets/own/font', exist_ok=True)
    res = {}
    for key in ('F1', 'F2', 'F3'):
        px, bits, dsc, shown, codes, ulist = build(key, vend[key])
        assert len(dsc) == 8 * (len(codes) + 1)
        open('assets/own/font/%s_codes.bin' % key, 'wb').write(ulist)
        open('assets/own/font/%s_bitmaps.bin' % key, 'wb').write(bits)
        open('assets/own/font/%s_glyphs.bin' % key, 'wb').write(dsc)
        res[key] = (px, shown)
        print(key, '%d px' % px, 'bitmaps %d bytes' % len(bits), 'glyphs %d' % len(codes), 'first code %d, span %d' % (codes[0], codes[-1] - codes[0] + 1))
    if len(sys.argv) > 2 and sys.argv[1] == '--sheet':
        S = 3
        sheet = Image.new('RGB', (1500, 520), (10, 20, 36))
        y0 = 10
        for key in ('F1', 'F2', 'F3'):
            lh, base = vend[key]['line_height'], vend[key]['base_line']
            x = 10
            for ch, rows, w, h, ox, oy, adv in res[key][1]:
                if x + adv * S > 1490:
                    x = 10; y0 += (lh + 4) * S
                top = y0 + (lh - base - h - oy) * S
                for yy, r in enumerate(rows):
                    for xx, v in enumerate(r):
                        if v:
                            c = (238 * v // 3, 246 * v // 3, 255 * v // 3)
                            for dy in range(S):
                                for dx in range(S):
                                    sheet.putpixel((int(x + (ox + xx) * S + dx), top + yy * S + dy), c)
                x += adv * S
            y0 += (lh + 6) * S
        sheet.save(sys.argv[2])


if __name__ == '__main__':
    main()
