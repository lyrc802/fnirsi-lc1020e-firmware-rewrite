#!/usr/bin/env python3
# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""inc2h.py - the constants of an assembler include file as a C header.

Usage (from firmware/): python3 -I ../tools/inc2h.py own/own.inc out.h [as flags]
The assembler itself evaluates every .equ (the file is assembled alone and its absolute symbols
are read back), so C and assembly cannot disagree. Values are unsigned 32-bit.
"""
import os
import subprocess
import sys
import tempfile

CROSS = os.environ.get('CROSS', 'arm-none-eabi-')


def main():
    inc, out, flags = sys.argv[1], sys.argv[2], sys.argv[3:]
    with tempfile.TemporaryDirectory() as d:
        src, obj = os.path.join(d, 'c.s'), os.path.join(d, 'c.o')
        with open(src, 'w') as f:
            f.write('\t.syntax unified\n\t.include "%s"\n' % inc)
        subprocess.run([CROSS + 'as', '-march=armv7e-m', '-mthumb', '-I', '.'] + flags + ['-o', obj, src], check=True)
        text = subprocess.run([CROSS + 'nm', obj], capture_output=True, text=True, check=True).stdout
    sym = sorted((p[2], int(p[0], 16)) for p in (line.split() for line in text.splitlines())
                 if len(p) == 3 and p[1] in 'aA')
    if not sym:
        sys.exit('inc2h.py: no constant in %s' % inc)
    guard = os.path.basename(out).upper().replace('.', '_')
    with open(out, 'w') as f:
        f.write('/* made by tools/inc2h.py from firmware/%s: do not edit */\n#ifndef %s\n#define %s\n' % (inc, guard, guard))
        f.writelines('#define %-16s 0x%08XU\n' % s for s in sym)
        f.write('#endif\n')


if __name__ == '__main__':
    main()
