# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""The three vendor fonts as our build holds them: metrics, code -> glyph id, glyph entries.
Reads build/own/APP_OWN.bin and the ELF symbols (run in the clone's firmware/ folder)."""
import json, os, struct, subprocess, sys

FONTS = {'F1': 'd_0802ce5c', 'F2': 'd_0802f0d8', 'F3': 'd_0802f5e8'}
SAVED = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'vendor_fonts.json')


def saved():
    """The vendor fonts as saved by `vfonts.py --save` from a build with the vendor font records
    (our build now points them at our own tables): metrics, codes, glyph entries, record symbols."""
    out = json.load(open(SAVED))
    for f in out.values():
        f['codes'] = {int(c): g for c, g in f['codes'].items()}
    return out


def load():
    syms = {l.split()[2]: int(l.split()[0], 16) for l in subprocess.run(
        ['arm-none-eabi-nm', 'build/own/app_own.elf'], capture_output=True, text=True).stdout.split('\n') if len(l.split()) == 3}
    img = open('build/own/APP_OWN.bin', 'rb').read()
    B = 0x08006000
    rd = lambda a, n: img[a - B:a - B + n]
    u32 = lambda a: struct.unpack('<I', rd(a, 4))[0]
    out = {}
    for key, name in FONTS.items():
        o = syms[name]
        lh, base = struct.unpack('<hh', rd(o + 8, 4))
        rec = u32(o + 0x10)
        bm, gd, cm, kd = struct.unpack('<IIII', rd(rec, 16))
        flags = struct.unpack('<H', rd(rec + 0x12, 2))[0]
        codes = {}
        for i in range(flags & 0x1FF):
            start, length, gid0, ul, ol, ln, typ = struct.unpack('<IHHIIHB', rd(cm + 20 * i, 19))
            if typ == 2:
                for k in range(length):
                    codes[start + k] = gid0 + k
            elif typ == 0:
                for k in range(length):
                    codes[start + k] = gid0 + rd(ol + k, 1)[0]
            elif typ == 3:
                for k in range(ln):
                    codes[start + struct.unpack('<H', rd(ul + 2 * k, 2))[0]] = gid0 + k
            else:
                for k in range(ln):
                    codes[start + struct.unpack('<H', rd(ul + 2 * k, 2))[0]] = gid0 + struct.unpack('<H', rd(ol + 2 * k, 2))[0]
        ng = max(codes.values()) + 1
        glyphs = []
        for g in range(ng):
            w0, bw, bh, ox, oy = struct.unpack('<IBBbb', rd(gd + 8 * g, 8))
            glyphs.append(dict(bmi=w0 & 0xFFFFF, adv=(w0 >> 20) / 16, w=bw, h=bh, ox=ox, oy=oy))
        lab = {}
        for s, a in syms.items():
            if s.startswith('d_'):
                lab.setdefault(a, s)
        out[key] = dict(obj=name, rec_label=lab[rec], line_height=lh, base_line=base, bpp=(flags >> 9) & 15, codes=codes, glyphs=glyphs,
                        rec=rec, bitmap=bm, dsc=gd, kern=kd, n=ng, syms=syms)
    return out


if __name__ == '__main__':
    if sys.argv[1:] == ['--save']:
        fs = load()
        for f in fs.values():
            del f['syms']
        json.dump(fs, open(SAVED, 'w'), indent=0)
    for k, f in load().items():
        cs = ''.join(chr(c) for c in sorted(f['codes']))
        H = f['glyphs'][f['codes'].get(ord('H'), f['codes'].get(ord('0')))]
        print(k, 'lh', f['line_height'], 'base', f['base_line'], 'glyphs', f['n'], repr(cs), 'H/0', H)
