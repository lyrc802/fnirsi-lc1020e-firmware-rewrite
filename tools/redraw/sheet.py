# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""Contact sheet of pictures: python sheet.py out.png [own] (run in firmware/; own = our renders)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw
import vpics
desc = [d for d in vpics.load() if d['bytes']]
S = 2; W = 1500; x = y = 8; rowh = 0; cells = []
for i, d in enumerate(desc):
    w, h = d['w'] * S, d['h'] * S + 14
    if x + w + 10 > W: x = 8; y += rowh + 10; rowh = 0
    cells.append((i, x, y, d)); x += max(w, 40) + 10; rowh = max(rowh, h)
im = Image.new('RGB', (W, y + rowh + 8), (40, 0, 40)); dr = ImageDraw.Draw(im)
for i, x, y, d in cells:
    rows = vpics.decode(d)
    pic = Image.new('RGBA', (d['w'], d['h']))
    pic.putdata([p for r in rows for p in r])
    bg = Image.new('RGBA', pic.size, (70, 70, 70, 255)); bg.alpha_composite(pic)
    im.paste(bg.convert('RGB').resize((d['w'] * S, d['h'] * S), Image.NEAREST), (x, y + 14))
    dr.text((x, y), '%d %s' % (i, d['label'][4:]), fill=(255, 255, 0))
im.save(sys.argv[1])
for i, x, y, d in cells:
    print(i, d['label'], 'cf%d %dx%d' % (d['cf'], d['w'], d['h']))
