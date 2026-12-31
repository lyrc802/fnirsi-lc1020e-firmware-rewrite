# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""Our own pictures for the "Reactance" look (notes/redraw.md), drawn at each vendor picture's size.

Run in the clone's firmware/ folder:  ../venv/bin/python -I <this> [--sheet out.png]
Writes assets/own/pic/<label>.bin (palette + pixels, the vendor format and byte count) for every
picture in DESIGN, and prints the list. Fonts: tools/redraw/fonts (SIL OFL)."""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw, ImageFont
import vpics

FONTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'fonts')
SEMI = os.path.join(FONTS, 'chakrapetch_ChakraPetch-SemiBold.ttf')
BOLD = os.path.join(FONTS, 'chakrapetch_ChakraPetch-Bold.ttf')
MED = os.path.join(FONTS, 'chakrapetch_ChakraPetch-Medium.ttf')
MONO = os.path.join(FONTS, 'sharetechmono_ShareTechMono-Regular.ttf')

BG, BAR, TILE, EDGE = (10, 20, 36), (18, 34, 58), (6, 16, 30), (33, 56, 90)
BLUE, ON_BLUE, ORANGE = (92, 184, 255), (8, 19, 31), (245, 181, 68)
TEXT, MUTED, GREEN, RED = (238, 246, 255), (157, 179, 204), (74, 222, 128), (255, 107, 107)
CLEAR = (0, 0, 0, 0)
SS = 4          # supersampling for shapes


def rgba(c, a=255):
    return tuple(c) + (a,)


def font(path, px):
    return ImageFont.truetype(path, px)


MU_SLANT = 0.22     # the micro sign leans like an italic one (as on the mock-ups)


def slant(im, x0, x1, base, k=MU_SLANT):
    """Lean the columns x0..x1 of im to the right (italic), rows above `base` move right."""
    x0, x1 = max(0, int(x0) - 2), min(im.width, int(x1) + 4)
    band = im.crop((x0, 0, x1, im.height))
    band = band.transform(band.size, Image.AFFINE, (1, k, -k * base, 0, 1, 0), resample=Image.BICUBIC)
    im.paste(Image.new(im.mode, band.size), (x0, 0))
    im.paste(band, (x0, 0))


def text_center(im, s, f, color, dy=0, dx=0):
    d = ImageDraw.Draw(im)
    l, t, r, b = d.textbbox((0, 0), s, font=f)
    x = round((im.width - (r - l)) / 2 - l + dx)
    y = round((im.height - (b - t)) / 2 - t + dy)
    if 'μ' not in s:
        d.text((x, y), s, font=f, fill=rgba(color))
        return
    layer = Image.new('RGBA', im.size, CLEAR)
    ImageDraw.Draw(layer).text((x, y), s, font=f, fill=rgba(color))
    i = s.index('μ')
    x0 = x + f.getlength(s[:i])
    slant(layer, x0, x0 + f.getlength('μ'), y + f.getmetrics()[0])
    im.alpha_composite(layer)


def shapes(w, h, draw_fn):
    """Draw with draw_fn(ImageDraw, scale) at SS x, return the w x h RGBA image."""
    big = Image.new('RGBA', (w * SS, h * SS), CLEAR)
    draw_fn(ImageDraw.Draw(big), SS)
    return big.resize((w, h), Image.LANCZOS)


def path_lines(d, s, pts, color, width):
    d.line([(x * s, y * s) for x, y in pts], fill=rgba(color), width=int(width * s), joint='curve')
    r = width * s / 2
    for x, y in (pts[0], pts[-1]):
        d.ellipse((x * s - r, y * s - r, x * s + r, y * s + r), fill=rgba(color))


def pill(w, h, fill, outline=None, r=4):
    def f(d, s):
        d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=r * s, fill=rgba(fill),
                            outline=rgba(outline) if outline else None, width=int(1.5 * s) if outline else 0)
    return shapes(w, h, f)


def label_pill(w, h, s, color=TEXT, fill=EDGE, size=15, path=SEMI):
    im = pill(w, h, fill)
    text_center(im, s, font(path, size), color)
    return im


def plain_text(w, h, s, color, size, path=SEMI, dy=0):
    im = Image.new('RGBA', (w, h), CLEAR)
    text_center(im, s, font(path, size), color, dy=dy)
    return im


# ---- icons (28 x 20 units, as on the canvas)
ZIG = [(1, 10), (6, 10), (8, 5.5), (11, 14.5), (14, 5.5), (17, 14.5), (20, 5.5), (22, 10), (27, 10)]


def icon(kind, w, h, tile=True):
    def f(d, s):
        if tile:
            d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=4 * s, fill=rgba(TILE))
        k = min((w - 4) / 28, (h - 4) / 20)
        ox, oy = (w - 28 * k) / 2, (h - 20 * k) / 2
        P = lambda pts: [(ox + x * k, oy + y * k) for x, y in pts]
        lw = 1.6
        if kind == 'C':
            for seg in ([(2, 10), (11.5, 10)], [(11.5, 3), (11.5, 17)], [(16.5, 3), (16.5, 17)], [(16.5, 10), (26, 10)]):
                path_lines(d, s, P(seg), TEXT, lw)
        elif kind == 'R':
            path_lines(d, s, P(ZIG), TEXT, lw)
        elif kind == 'L':
            pts = [(1, 13), (4, 13)]
            import math
            for hump in range(4):
                x0 = 4 + 5 * hump
                for i in range(1, 13):
                    a = math.pi * i / 12
                    pts.append((x0 + 2.5 - 2.5 * math.cos(a), 13 - 2.5 * math.sin(a) * 1.6))
            pts.append((27, 13))
            path_lines(d, s, P(pts), TEXT, lw)
        elif kind == 'Z':
            import math
            pts = [(1, 10), (5, 10)] + [(5 + 16 * i / 40, 10 - 6.5 * math.sin(2 * math.pi * i / 40)) for i in range(41)] + [(27, 10)]
            path_lines(d, s, P(pts), TEXT, lw)
        elif kind == 'A':
            cx, cy, r = ox + 12 * k, oy + 9 * k, 5.5 * k
            d.ellipse(((cx - r) * s, (cy - r) * s, (cx + r) * s, (cy + r) * s), outline=rgba(TEXT), width=int(lw * s))
            path_lines(d, s, P([(16, 13), (21.5, 18.5)]), TEXT, lw)
    return shapes(w, h, f)


def coil(x0, y, n, r):
    """n humps of radius r from (x0, y) to the right: points of a coil."""
    return [(x0 + r * (2 * i + 1) - r * math.cos(a), y - 1.35 * r * math.sin(a)) for i in range(n) for a in [math.pi * j / 10 for j in range(11)]]


def circuit(kind, w, h):
    """Orange R-C series / parallel model ('S', 'P'); with a coil in place of the C: 'SL', 'PL'."""
    def f(d, s):
        if kind == 'SL':
            k = min((w - 2) / 44, (h - 2) / 16); ox, oy = (w - 44 * k) / 2, (h - 16 * k) / 2
            P = lambda pts: [(ox + x * k, oy + y * k) for x, y in pts]
            path_lines(d, s, P([(1, 8), (3, 8), (4.5, 3), (7, 13), (9.5, 3), (12, 13), (14.5, 3), (16, 8), (20, 8)]), ORANGE, 1.4)
            path_lines(d, s, P([(20, 8)] + coil(20, 8, 3, 3.2) + [(43, 8)]), ORANGE, 1.4)
            return
        if kind == 'PL':
            k = min((w - 2) / 40, (h - 2) / 26); ox, oy = (w - 40 * k) / 2, (h - 26 * k) / 2
            P = lambda pts: [(ox + x * k, oy + y * k) for x, y in pts]
            for seg in ([(1, 12), (7, 12)], [(33, 12), (39, 12)], [(7, 4), (7, 22)], [(33, 4), (33, 22)],
                        [(7, 4), (11, 4), (13, 1.5), (16, 6.5), (19, 1.5), (22, 6.5), (25, 1.5), (27, 4), (33, 4)],
                        [(7, 22), (10.4, 22)] + coil(10.4, 22, 3, 3.2) + [(33, 22)]):
                path_lines(d, s, P(seg), ORANGE, 1.4)
            return
        if kind == 'S':          # 44 x 16 units
            k = min((w - 2) / 44, (h - 2) / 16); ox, oy = (w - 44 * k) / 2, (h - 16 * k) / 2
            P = lambda pts: [(ox + x * k, oy + y * k) for x, y in pts]
            path_lines(d, s, P([(1, 8), (5, 8), (7, 3), (10, 13), (13, 3), (16, 13), (19, 3), (21, 8), (26, 8)]), ORANGE, 1.4)
            path_lines(d, s, P([(26, 2), (26, 14)]), ORANGE, 1.4); path_lines(d, s, P([(30, 2), (30, 14)]), ORANGE, 1.4)
            path_lines(d, s, P([(30, 8), (43, 8)]), ORANGE, 1.4)
        else:                    # 40 x 26 units
            k = min((w - 2) / 40, (h - 2) / 26); ox, oy = (w - 40 * k) / 2, (h - 26 * k) / 2
            P = lambda pts: [(ox + x * k, oy + y * k) for x, y in pts]
            for seg in ([(1, 12), (7, 12)], [(33, 12), (39, 12)], [(7, 4), (7, 20)], [(33, 4), (33, 20)],
                        [(7, 4), (11, 4), (13, 1.5), (16, 6.5), (19, 1.5), (22, 6.5), (25, 1.5), (27, 4), (33, 4)],
                        [(7, 20), (18, 20)], [(18, 15), (18, 25)], [(22, 15), (22, 25)], [(22, 20), (33, 20)]):
                path_lines(d, s, P(seg), ORANGE, 1.4)
    return shapes(w, h, f)


def digit(ch, w, h):
    im = Image.new('RGBA', (w, h), CLEAR)
    if ch == ' ':
        return im
    f = font(MONO, 66)
    tmp = Image.new('RGBA', (120, 120), CLEAR)
    ImageDraw.Draw(tmp).text((10, 0), ch, font=f, fill=rgba(TEXT))
    box = tmp.getbbox()
    g = tmp.crop(box)
    if ch == '.':
        g = g.resize((min(w, g.width), min(g.height, w)), Image.LANCZOS)
        im.alpha_composite(g, ((w - g.width) // 2, h - g.height - 1))
        return im
    if ch == '-':
        g = g.resize((w, h), Image.LANCZOS)
        return g
    sc = min((w - 2) / g.width, (h - 1) / g.height)
    g = g.resize((max(1, round(g.width * sc)), max(1, round(g.height * sc))), Image.LANCZOS)
    im.alpha_composite(g, ((w - g.width) // 2, h - g.height))
    return im


def battery(level, w, h):
    col = RED if level <= 1 else GREEN
    def f(d, s):
        bw = w - 4
        d.rounded_rectangle((1 * s, 1 * s, (bw) * s, (h - 1) * s), radius=3 * s, outline=rgba(col), width=int(1.6 * s))
        d.rounded_rectangle(((bw + 0.8) * s, (h / 2 - 3) * s, (w - 0.5) * s, (h / 2 + 3) * s), radius=1 * s, fill=rgba(col))
        n = 4
        gx0, gx1, gy0, gy1 = 4, bw - 3, 4, h - 4
        cw = (gx1 - gx0 - (n - 1) * 1.5) / n
        for i in range(level):
            x = gx0 + i * (cw + 1.5)
            d.rectangle((x * s, gy0 * s, (x + cw) * s, gy1 * s), fill=rgba(col))
    return shapes(w, h, f)


def field_box(w, h, sel):
    def f(d, s):
        d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=4 * s, fill=rgba(BAR))
        band = 22
        d.rounded_rectangle((0, 0, w * s - 1, band * s), radius=4 * s, fill=rgba(BLUE if sel else EDGE))
        d.rectangle((0, (band - 4) * s, w * s - 1, band * s), fill=rgba(BLUE if sel else EDGE))
    return shapes(w, h, f)


def card(w, h, band, title_fill=EDGE):
    def f(d, s):
        d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=6 * s, fill=rgba(BAR))
        d.rounded_rectangle((0, 0, w * s - 1, band * s), radius=6 * s, fill=rgba(title_fill))
        d.rectangle((0, (band - 6) * s, w * s - 1, band * s), fill=rgba(title_fill))
    return shapes(w, h, f)


def settings_row(w, h, sel):
    """One settings row. The row object is 40 px and repeats the 36 px picture, so its first
    4 rows show again below it: they stay clear (a card of 32 px, 8 px apart). Unselected rows
    are one flat color; only the selected one has the blue label tab and outline."""
    split, top = 118, 4
    def f(d, s):
        box = (0, top * s, w * s - 1, h * s - 1)
        d.rounded_rectangle(box, radius=5 * s, fill=rgba(BAR))
        if sel:
            d.rounded_rectangle((0, top * s, split * s, h * s - 1), radius=5 * s, fill=rgba(BLUE))
            d.rectangle(((split - 6) * s, top * s, split * s, h * s - 1), fill=rgba(BLUE))
            d.rounded_rectangle(box, radius=5 * s, outline=rgba(BLUE), width=2 * s)
    return shapes(w, h, f)


def chevron(w, h):
    # a filled right-pointing triangle (was a ">" stroke): RIGHT now opens the row
    def f(d, s):
        cx = w / 2
        d.polygon([((cx - 3) * s, 3 * s), ((cx + 4) * s, h / 2 * s), ((cx - 3) * s, (h - 3) * s)], fill=rgba(TEXT))
    return shapes(w, h, f)


def gear_sliders(w, h):
    def f(d, s):
        for i, (y, kx) in enumerate(((6, 9), (12.5, 16), (19, 7))):
            path_lines(d, s, [(3, y), (w - 3, y)], TEXT, 1.6)
            r = 2.6
            d.ellipse(((kx - r) * s, (y - r) * s, (kx + r) * s, (y + r) * s), fill=rgba(BAR), outline=rgba(TEXT), width=int(1.6 * s))
    return shapes(w, h, f)


def speaker(w, h):
    def f(d, s):
        d.polygon([(1 * s, 4.5 * s), (4 * s, 4.5 * s), (8 * s, 1 * s), (8 * s, (h - 1) * s), (4 * s, (h - 4.5) * s), (1 * s, (h - 4.5) * s)], fill=rgba(TEXT))
        d.arc((7 * s, 3 * s, 12 * s, (h - 3) * s), -60, 60, fill=rgba(TEXT), width=int(1.4 * s))
        d.arc((8 * s, 0.5 * s, 15.5 * s, (h - 0.5) * s), -60, 60, fill=rgba(TEXT), width=int(1.4 * s))
    return shapes(w, h, f)


def bell(w, h):
    def f(d, s):
        d.pieslice((3 * s, 1.5 * s, (w - 3) * s, (h + 4) * s), 180, 360, fill=rgba(TEXT))
        d.rectangle((3 * s, (h / 2 + 1) * s, (w - 3) * s, (h - 4) * s), fill=rgba(TEXT))
        d.rectangle((1.5 * s, (h - 4.5) * s, (w - 1.5) * s, (h - 3) * s), fill=rgba(TEXT))
        d.ellipse(((w / 2 - 1.8) * s, (h - 3.2) * s, (w / 2 + 1.8) * s, (h - 0.2) * s), fill=rgba(TEXT))
    return shapes(w, h, f)


def led(w, h):
    def f(d, s):
        d.pieslice((2 * s, 3 * s, (w - 2) * s, (h + 2) * s), 180, 360, outline=rgba(TEXT), width=int(1.5 * s))
        d.rectangle((2 * s, (h - 4) * s, (w - 2) * s, (h - 1) * s), fill=rgba(TEXT))
        path_lines(d, s, [(w / 2, 0.8), (w / 2, 2)], TEXT, 1.3)
        path_lines(d, s, [(1, 3.5), (2.2, 4.7)], TEXT, 1.3); path_lines(d, s, [(w - 1, 3.5), (w - 2.2, 4.7)], TEXT, 1.3)
    return shapes(w, h, f)


def toggle(w, h, on):
    """OFF | ON in one switch (the words are the switch): the chosen half filled
    (ON blue with dark text, OFF the edge colour with white text), the other word muted."""
    def f(d, s):
        d.rounded_rectangle((0, 1 * s, (w - 1) * s, (h - 2) * s), radius=(h / 2 - 1.5) * s, fill=rgba(BAR), outline=rgba(EDGE), width=1 * s)
        half = (w / 2, w - 1) if on else (0, w / 2)
        d.rounded_rectangle((half[0] * s, 1 * s, half[1] * s, (h - 2) * s), radius=(h / 2 - 1.5) * s, fill=rgba(BLUE if on else EDGE))
    im = shapes(w, h, f)
    d = ImageDraw.Draw(im)
    fnt = font(BOLD, 10)
    for word, cx, act in (('OFF', w / 4, not on), ('ON', 3 * w / 4, on)):
        col = (ON_BLUE if on else TEXT) if act else MUTED
        l, tp, r, b = d.textbbox((0, 0), word, font=fnt)
        d.text((round(cx - (r - l) / 2 - l), round((h - 1 - (b - tp)) / 2 - tp)), word, font=fnt, fill=rgba(col))
    return im


def wordmark(w, h):
    im = Image.new('RGBA', (w, h), CLEAR)
    d = ImageDraw.Draw(im)
    f = font(BOLD, 19)
    a, b = 'React', 'ance'
    wa = d.textlength(a, font=f); wb = d.textlength(b, font=f)
    l, t, r, bt = d.textbbox((0, 0), a + b, font=f)
    x = (w - (wa + wb)) / 2; y = (h - (bt - t)) / 2 - t
    d.text((round(x), round(y)), a, font=f, fill=rgba(TEXT))
    d.text((round(x + wa), round(y)), b, font=f, fill=rgba(BLUE))
    return im


def ring(w, h):
    def f(d, s):
        d.ellipse((2 * s, 2 * s, (w - 2) * s, (h - 2) * s), outline=rgba(TEXT), width=int(2 * s))
    return shapes(w, h, f)


def flat(w, h, color):
    return Image.new('RGBA', (w, h), rgba(color))


# label -> function(w, h) of the new picture; labels from vpics (vendor addresses)
D = {}
for lab, ch in zip(['d_08030858', 'd_08031188', 'd_08031ab8', 'd_080323e8', 'd_08032d18', 'd_08033648', 'd_08033f78',
                    'd_080348a8', 'd_080351d8'], '123456789'):
    D[lab] = (lambda c: lambda w, h: digit(c, w, h))(ch)
D['d_080352b4'] = lambda w, h: digit('.', w, h)
D['d_08035710'] = lambda w, h: digit('-', w, h)
D['d_08036040'] = lambda w, h: digit(' ', w, h)
D['d_08036970'] = lambda w, h: digit('L', w, h)
for lab, u in zip(['d_08036b24', 'd_08036cd8', 'd_08036e8c', 'd_08037040', 'd_080371f4', 'd_080373a8', 'd_0803756c',
                   'd_08037720', 'd_080378d4', 'd_08037a88', 'd_08037c3c'],
                  ['mΩ', 'Ω', 'kΩ', 'MΩ', 'pF', 'nF', 'μF', 'mF', 'μH', 'mH', 'H']):
    D[lab] = (lambda t: lambda w, h: plain_text(w, h, t, MUTED, 17, MED))(u)
D['d_08038ea8'] = lambda w, h: field_box(w, h, False)
D['d_0803a114'] = lambda w, h: field_box(w, h, True)
D['d_0803b15c'] = lambda w, h: pill(w, h, BAR, r=6)     # the part letter's box, no 1ST / 2ND
D['d_0803c1a4'] = lambda w, h: pill(w, h, BAR, r=6)
D['d_0803c404'] = lambda w, h: label_pill(w, h, 'HOLD', size=14)
D['d_0803cdc4'] = lambda w, h: plain_text(w, h, 'AUTO', ORANGE, 16, BOLD)
D['d_0803cff4'] = lambda w, h: circuit('S', w, h)
D['d_0803d224'] = lambda w, h: circuit('P', w, h)
def theta(w, h, color):
    def f(d, s):
        d.ellipse((2.5 * s, 2 * s, (w - 2.5) * s, (h - 2) * s), outline=rgba(color), width=int(2.4 * s))
        d.rectangle((3 * s, (h / 2 - 1.2) * s, (w - 3) * s, (h / 2 + 1.2) * s), fill=rgba(color))
    return shapes(w, h, f)


for lab, ch in zip(['d_0803d2fc', 'd_0803d3d4', 'd_0803d4ac', 'd_0803d584', 'd_0803d65c', 'd_0803d734', 'd_0803d80c', 'd_0803d8e4'],
                   'RCDLθQXZ'):
    D[lab] = (lambda c: lambda w, h: theta(w, h, BLUE) if c == '\u03b8' else plain_text(w, h, c, BLUE, 19, BOLD, dy=0))(ch)
for lab, k in zip(['d_0803da44', 'd_0803dba4', 'd_0803dd04', 'd_0803de64', 'd_0803dfc4'], 'ZACLR'):
    D[lab] = (lambda c: lambda w, h: icon(c, w, h))(k)
D['d_0803e250'] = lambda w, h: label_pill(w, h, 'REL', size=15)
D['d_08040a28'] = lambda w, h: ring(w, h)
D['d_08040c9c'] = lambda w, h: label_pill(w, h, 'FAST', size=15)
D['d_08040f10'] = lambda w, h: label_pill(w, h, 'SLOW', size=15)
D['d_08041184'] = lambda w, h: label_pill(w, h, 'PREC', size=15)
D['d_08044150'] = lambda w, h: flat(w, h, BAR)
D['d_080442e4'] = lambda w, h: gear_sliders(w, h)
for lab, lv in zip(['d_08044440', 'd_0804459c', 'd_080446e8', 'd_08044990'], (0, 1, 2, 4)):
    D[lab] = (lambda n: lambda w, h: battery(n, w, h))(lv)
D['d_0804bbf8'] = lambda w, h: settings_row(w, h, True)
D['d_0804bd24'] = lambda w, h: chevron(w, h)
D['d_0804cac0'] = lambda w, h: wordmark(w, h)
D['d_0804cb74'] = lambda w, h: speaker(w, h)
D['d_0804cc40'] = lambda w, h: bell(w, h)
D['d_0804da5c'] = lambda w, h: led(w, h)
D['d_0804fa98'] = lambda w, h: toggle(w, h, False)


def tol_strip(w, h):
    im = Image.new('RGBA', (w, h), CLEAR)
    d = ImageDraw.Draw(im)
    f = font(SEMI, 19)
    for s, x in (('DEV:', 70), ('%', 222)):          # the deviation (TOL is the NOM row's now)
        l, tt, r, b = d.textbbox((0, 0), s, font=f)
        d.text((x - l, 2 - tt), s, font=f, fill=rgba(MUTED))
    d.line((0, 27, w - 1, 27), fill=rgba(EDGE), width=1)
    d.line((0, h - 2, w - 1, h - 2), fill=rgba(EDGE), width=1)
    for s, x0, x1 in (('NOM', 3, 54), ('TOL', 166, 212)):   # checker: CNT moved to the part box
        p = label_pill(x1 - x0 + 1, 26, s, size=15)
        im.alpha_composite(p, (x0, 31))
    return im


def cursor_bar(w, h):
    return shapes(w, h, lambda d, s: d.rounded_rectangle((0.5 * s, 0.5 * s, (w - 0.5) * s, (h - 0.5) * s), radius=1.5 * s, fill=rgba(TEXT)))


D['d_0802ff28'] = lambda w, h: digit('0', w, h)
D['d_0804095c'] = tol_strip
D['d_08044844'] = lambda w, h: battery(3, w, h)
D['d_0804a5bc'] = lambda w, h: settings_row(w, h, False)
D['d_0804bda4'] = cursor_bar
D['d_0804fce0'] = lambda w, h: toggle(w, h, True)


def encode(im, cf):
    n = 16 if cf == 9 else 256
    q = im.quantize(colors=n, method=Image.Quantize.FASTOCTREE)
    pal = q.getpalette('RGBA')[:4 * n]
    pal += [0] * (4 * n - len(pal))
    out = bytearray()
    for i in range(n):
        R, G, B, A = pal[4 * i:4 * i + 4]
        out += bytes((B, G, R, A))
    px = list(q.getdata())
    w, h = im.size
    for y in range(h):
        row = px[y * w:(y + 1) * w]
        if cf == 10:
            out += bytes(row)
        else:
            for x in range(0, w, 2):
                a = row[x]; b = row[x + 1] if x + 1 < w else 0
                out.append((a << 4) | b)
    return bytes(out)


def shades(im, color, n=5):
    """cf 9 of a picture of one color in n steps of alpha: packs to two thirds (the circuit icons)."""
    r, g, b = rgba(color)[:3]
    out = bytearray(b''.join(bytes((b, g, r, round(255 * i / (n - 1)) if i < n else 0)) for i in range(16)))
    px = [round(v * (n - 1) / 255) for v in im.getchannel('A').getdata()]
    for y in range(im.height):
        row = px[y * im.width:(y + 1) * im.width] + [0]
        out += bytes(row[x] << 4 | row[x + 1] for x in range(0, im.width, 2))
    return bytes(out)


# The 8-bit pictures (cf 10: 256-entry palette, 1 B/px) of <= 16 colors, stored as cf 9 (16 entries, 4 bit/px):
# the same palette colors and pixels (flash audit 2026-12-21). pack_pics.py then packs every picture.
TO4 = {'d_0802ff28', 'd_08030858', 'd_08031188', 'd_08031ab8', 'd_080323e8', 'd_08032d18', 'd_08033648', 'd_08033f78',
       'd_080348a8', 'd_080351d8', 'd_08035710', 'd_08036040', 'd_08036970', 'd_08038ea8', 'd_0803a114', 'd_0803b15c',
       'd_0803c1a4', 'd_08044150'}


def to4(b, w, h):
    """cf 10 bytes -> cf 9 bytes with the same pixels: the used palette entries in index order (unused 0), each
    pixel's new index, two per byte, the left one in the high nibble, rows padded to a whole byte."""
    px = b[1024:1024 + w * h]
    used = sorted(set(px))
    assert len(px) == w * h and len(used) <= 16, ('more than 16 colors', len(used))
    new = {c: i for i, c in enumerate(used)}
    out = bytearray(b''.join(b[4 * c:4 * c + 4] for c in used) + bytes(4 * (16 - len(used))))
    for y in range(h):
        row = [new[c] for c in px[y * w:(y + 1) * w]] + [0]
        out += bytes((row[x] << 4) | row[x + 1] for x in range(0, w, 2))
    return bytes(out)


def main():
    desc = {d['label']: d for d in vpics.load()}
    os.makedirs('assets/own/pic', exist_ok=True)
    made = []
    for lab, fn in D.items():
        d = desc[lab]
        im = fn(d['w'], d['h']).convert('RGBA')
        assert im.size == (d['w'], d['h']), lab
        b = shades(im, ORANGE) if lab in ('d_0803cff4', 'd_0803d224') else encode(im, d['cf'])
        assert len(b) == d['size'], (lab, len(b), d['size'])
        if lab in TO4:
            b = to4(b, d['w'], d['h'])
        open('assets/own/pic/%s.bin' % lab[2:], 'wb').write(b)
        made.append((lab, d, im))
    for n, kind in (('coils', 'SL'), ('coilp', 'PL')):      # ours only (view.s vw_circ)
        open('assets/own/pic/%s.bin' % n, 'wb').write(shades(circuit(kind, 43, 22).convert('RGBA'), ORANGE))
    if len(sys.argv) > 2 and sys.argv[1] == '--sheet':
        S = 3; W = 1500; x = y = 8; rowh = 0; cells = []
        for lab, d, im in made:
            w, h = d['w'] * S, d['h'] * S
            if x + w + 10 > W: x = 8; y += rowh + 26; rowh = 0
            cells.append((x, y, lab, im)); x += max(w, 60) + 12; rowh = max(rowh, h)
        sheet = Image.new('RGB', (W, y + rowh + 30), BG)
        dr = ImageDraw.Draw(sheet)
        for x, y, lab, im in cells:
            # show the 16 / 256 color result, as the meter does
            q = im.quantize(colors=16 if desc[lab]['cf'] == 9 else 256, method=Image.Quantize.FASTOCTREE).convert('RGBA')
            bg = Image.new('RGBA', im.size, rgba(BG)); bg.alpha_composite(q)
            sheet.paste(bg.convert('RGB').resize((im.width * S, im.height * S), Image.NEAREST), (x, y + 14))
            dr.text((x, y), lab[4:], fill=(255, 255, 0))
        sheet.save(sys.argv[2])
    print(len(made), 'pictures')


if __name__ == '__main__':
    main()
