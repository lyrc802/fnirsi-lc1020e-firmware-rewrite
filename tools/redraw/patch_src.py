# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""Point the vendor pictures' data at our own (assets/own/pic/<label>.bin) under .ifdef OWN, in place.

Run in the clone root after gen_pics.py: ../venv/bin/python -I <this>   (idempotent)
- src/rodata_0*.s: the data label of each picture gets (or keeps) an .ifdef OWN branch with
  `.incbin "assets/own/pic/<label>.bin"` plus the rest of the vendor block (padding), so every
  address stays where it is.
- tests/check_pack.py: one PATCHES entry per picture between the "redraw pictures" markers.
- A picture whose file is smaller than the vendor data (gen_pics.py TO4: cf 10 stored as cf 9): its OWN branch
  is the file + the vendor tail line it had + .p2align 2 when needed, its descriptor gets the cf 9 header and
  size under .ifdef OWN (PATCHES entry of 8 bytes), and the rest of the vendor data block is freed (check_pack
  FREED, between the "redraw shrunk" markers): everything after it moves down, as with the freed fonts."""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.chdir('firmware')
import vpics

TAG = '@ redraw: our picture (lc1020e/tools/redraw/gen_pics.py)'
pics = {f[:-4] for f in os.listdir('assets/own/pic') if f.endswith('.bin')}
desc = [d for d in vpics.load() if d['label'][2:] in pics]
import glob
srcs = {f: open(f).read() for f in sorted(glob.glob('src/rodata_0*.s'))}
by_file = {}
for d in desc:
    home = [f for f, s in srcs.items() if re.search(r'^%s:(\s|$)' % d['data'], s, re.M)]
    assert len(home) == 1, (d['label'], home)
    by_file.setdefault(home[0], []).append(d)
from redraw_src import dsize, split_run

entries, freed = [], []


def shrink(d, n):
    """The descriptor of d with the cf 9 header and size n under .ifdef OWN, in whichever source holds it."""
    L = d['label']
    hdr = (int(d['hdr'], 16) & ~0x1F) | 9
    for f in srcs:
        t = open(f).read()
        m = re.search(r'^%s:\n(\t\.word 0x[0-9a-f]{8}\t+@ cf 10, .*\n\t\.word \d+\t+@ size\n)' % L, t, re.M)
        if m:
            own = '\t.word 0x%08x\t\t@ cf 9, %d x %d (redraw: 16 colors, gen_pics.py TO4)\n\t.word %d\t\t\t@ size\n' \
                  % (hdr, d['w'], d['h'], n)
            open(f, 'w').write(t[:m.start(1)] + '.ifdef OWN\n' + own + '.else\n' + m.group(1) + '.endif\n' + t[m.end(1):])
            break
    entries.append((int(L[2:], 16), 8, 'descriptor of %s: cf 9, size %d (redraw, gen_pics.py TO4)' % (L, n)))


for f, ds in by_file.items():
    t = open(f).read()
    for d in ds:
        X, i, lab = d['data'], d['inc'], d['label'][2:]
        n = os.path.getsize('assets/own/pic/%s.bin' % lab)
        if n < d['size']:                    # stored in 4 bits
            m = re.search(r'^%s:(?:\t.*)?\n\.ifdef OWN\n((?:.*\n)*?)\.else\n' % X, t, re.M)
            assert m, (d['label'], 'a shrunk picture needs its OWN branch')
            keep = [ln for ln in m.group(1).split('\n')[:-1] if 'assets/own/pic' not in ln and '.p2align' not in ln
                    and not ln.startswith('@')]
            tail = sum(int(re.search(r', \d+, (\d+)$', ln).group(1)) for ln in keep)
            pad = (-(n + tail)) % 4
            assert pad == 0 or tail == 0, (d['label'], n, tail)
            own = '%s %s\n\t.incbin "assets/own/pic/%s.bin"\n' % (TAG, d['label'], lab) + ''.join(ln + '\n' for ln in keep)
            own += '\t.p2align 2\n' if pad else ''
            t = t[:m.start(1)] + own + t[m.end(1):]
            a = int(X[2:], 16)
            entries.append((a, n + pad, 'picture data of %s, cf 9 (redraw, assets/own/pic/%s.bin)' % (d['label'], lab)))
            freed.append((a + n + pad, a + d['size'] - 1))
            open(f, 'w').write(t)
            shrink(d, n)
            t = open(f).read()
            continue
        if '%s %s\n\t.incbin "assets/own/pic/%s.bin", ' % (TAG, d['label'], lab) in t:     # split run, done
            entries.append((int(X[2:], 16), d['size'], 'picture data of %s (redraw, assets/own/pic/%s.bin)' % (d['label'], lab)))
            continue
        if i is None or d['avail'] < d['size']:
            t = split_run(t, X, d, lab, TAG, 'assets/own/pic/%s.bin' % lab)
            entries.append((int(X[2:], 16), d['size'], 'picture data of %s (redraw, assets/own/pic/%s.bin)' % (d['label'], lab)))
            continue
        rest = d['avail'] - d['size']
        own = '%s %s\n\t.incbin "assets/own/pic/%s.bin"\n' % (TAG, d['label'], lab)
        if rest:
            own += '\t.incbin "%s", %d, %d\n' % (i['bin'], i['off'] + d['size'], rest)
        vend = '\t.incbin "%s"%s%s\n' % (i['bin'], ', %d' % i['off'] if i['off'] or i['len'] is not None else '',
                                          ', %d' % i['len'] if i['len'] is not None else '')
        # already wrapped: replace the OWN branch
        m = re.search(r'^%s:\n\.ifdef OWN\n((?:.*\n)*?)\.else\n' % X, t, re.M)
        if m:
            t = t[:m.start(1)] + own + t[m.end(1):]
        else:
            m = re.search(r'^%s:\n(\t\.incbin "[^"]+"(?:, \d+)?(?:, \d+)?\n)' % X, t, re.M)
            if not m or d['avail'] < d['size']:
                t = split_run(t, X, d, lab, TAG, 'assets/own/pic/%s.bin' % lab)
                entries.append((int(X[2:], 16), d['size'], 'picture data of %s (redraw, assets/own/pic/%s.bin)' % (d['label'], lab)))
                continue
            assert m.group(1) == vend, (m.group(1), vend)
            t = t[:m.start(1)] + '.ifdef OWN\n' + own + '.else\n' + m.group(1) + '.endif\n' + t[m.end(1):]
        entries.append((int(X[2:], 16), d['size'], 'picture data of %s (redraw, assets/own/pic/%s.bin)' % (d['label'], lab)))
    open(f, 'w').write(t)

os.chdir('..')
p = 'tests/check_pack.py'
t = open(p).read()
A, B = '    # redraw pictures (generated by lc1020e/tools/redraw/patch_src.py)\n', '    # redraw pictures end\n'
body = ''.join('    (0x%08X, %d, %r),\n' % e for e in sorted(entries))
if A in t:
    t = t[:t.index(A) + len(A)] + body + t[t.index(B):]
else:
    k = t.index('PATCHES = [\n') + len('PATCHES = [\n')
    t = t[:k] + A + body + B + t[k:]
A, B = '    # redraw shrunk (generated by lc1020e/tools/redraw/patch_src.py)\n', '    # redraw shrunk end\n'
t = t[:t.index(A) + len(A)] + ''.join('    (0x%08X, 0x%08X),\n' % e for e in sorted(freed)) + t[t.index(B):]
open(p, 'w').write(t)
print(len(entries), 'pictures patched')
