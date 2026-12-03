# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""Source editing helpers for the redraw patchers (patch_src.py, patch_fonts.py)."""
import os, re


def dsize(line):
    """Bytes of one data directive line, or None for a line that holds no data."""
    s = line.split('@')[0].strip()
    if not s or s.endswith(':') or s.startswith('.global') or s.startswith('.p2align') and False:
        return None if not s.startswith('.p2align') else 'align'
    m = re.match(r'\.incbin "([^"]+)"(?:, (\w+))?(?:, (\w+))?$', s)
    if m:
        off = int(m.group(2) or '0', 0)
        return int(m.group(3), 0) if m.group(3) else os.path.getsize(m.group(1)) - off
    m = re.match(r'\.(ascii|asciz|string) "((?:[^"\\]|\\.)*)"$', s)
    if m:
        body = re.sub(r'\\([0-7]{1,3}|.)', 'x', m.group(2))
        return len(body) + (m.group(1) != 'ascii')
    m = re.match(r'\.(byte|hword|short|word) (.*)$', s)
    if m:
        return {'byte': 1, 'hword': 2, 'short': 2, 'word': 4}[m.group(1)] * len(m.group(2).split(','))
    if s.startswith('.section') or s.startswith('.ifdef') or s.startswith('.else') or s.startswith('.endif'):
        return 'stop'
    raise ValueError('unknown line in a picture run: %r' % line)


def split_run(t, X, d, lab, tag, path):
    """Replace the data lines from X: on that make up d['size'] bytes by pieces of our file, keeping
    every label and comment line where it is (one .ifdef OWN per data line)."""
    lines = t.split('\n')
    k = next(j for j, l in enumerate(lines) if l == X + ':' or l.startswith(X + ':\t') or l.startswith(X + ': '))
    i, done, out = k + 1, 0, lines[:k + 1]
    while done < d['size']:
        ln = lines[i]; n = dsize(ln)
        assert n not in ('stop', 'align'), (X, ln)
        if n is None:
            out.append(ln); i += 1; continue
        take = min(n, d['size'] - done)
        own = ['.ifdef OWN', '%s %s' % (tag, d['label']), '\t.incbin "%s", %d, %d' % (path, done, take)]
        if take < n:        # the line goes on past the picture: keep its tail (only an .incbin can be cut)
            m = re.match(r'\t\.incbin "([^"]+)"(?:, (\w+))?', ln)
            if m:
                own.append('\t.incbin "%s", %d, %d' % (m.group(1), int(m.group(2) or '0', 0) + take, n - take))
            else:               # .word / .byte values: the bytes after the picture, as .byte
                m = re.match(r'\t\.(word|byte) ([^@]*)', ln)
                assert m, (X, ln)
                vals = [int(v, 0) for v in m.group(2).split(',')]
                raw = b''.join(v.to_bytes(4 if m.group(1) == 'word' else 1, 'little') for v in vals)
                own.append('\t.byte ' + ', '.join('0x%02x' % b for b in raw[take:]))
        out += own + ['.else', ln, '.endif']
        done += take; i += 1
    return '\n'.join(out + lines[i:])

