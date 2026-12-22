# Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
"""fit_model.py - Python model of the amplitude fit on the meter (firmware/own/fit.s, idea 2 step 5),
float32 step for step as the firmware computes it (double results rounded once to float32: exact for
+ - * / sqrt). Input: the 16-byte records of the sweep area (amp.s); output: the record body (META,
GAIN, sections copied, OFFS) and the fitted values. Used by test_own_fit.py.
"""
import math
import struct

_F = struct.Struct('<f')


def f32(x):
    return _F.unpack(_F.pack(x))[0]


def u2f(u):
    return struct.unpack('<f', struct.pack('<I', u))[0]


def f2u(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


NMAX = 88
A0 = f32(1.141)
C16K = f32(1.0 / 16000.0)
LN2 = f32(math.log(2.0))
SQRT2_BITS = 0x3FB504F3
EPS_ID = f32(1e-6)
LN100, LN1E5, LN11K = f32(math.log(100.0)), f32(math.log(1e5)), f32(math.log(11000.0))
NODES = (2047.5, 1600.0, 1141.0, 880.0, 680.0, 520.0, 400.0, 310.0, 240.0, 185.0, 140.0, 50.0, 10.0, 2.0, 0.5)
NODE_AV = tuple(f32(a / 1000.0 - 1.141) for a in NODES)
LN_C = tuple(f32(1.0 / k) for k in (9, 7, 5, 3))
AT_C = tuple(f32(c) for c in (-1.0 / 11, 1.0 / 9, -1.0 / 7, 1.0 / 5, -1.0 / 3))
# passes: (fi, comp 0 magnitude / 1 phase, free P, curves)
PASSES = ((2, 0, 1, 1), (2, 1, 0, 1), (3, 0, 0, 1), (3, 1, 0, 1),
          (4, 0, 0, 1), (4, 1, 0, 1), (0, 0, 0, 0), (0, 1, 0, 0))
SLOT = {0: 0, 2: 1, 3: 2, 4: 3}
META_NOTE = b'amplitude fit'
SEC_LEN = {2: 64, 3: 84, 4: 28, 5: 4}


def lnf(x):
    """ln x, x > 0 finite: exponent split, mantissa in [0.707, 1.414), 2 atanh series to u^9."""
    b = f2u(x)
    e = (b >> 23) - 127
    mb = (b & 0x7FFFFF) | 0x3F800000
    if mb > SQRT2_BITS:
        mb -= 0x00800000
        e += 1
    m = u2f(mb)
    u = f32(f32(m - 1.0) / f32(m + 1.0))
    u2 = f32(u * u)
    p = LN_C[0]
    for c in LN_C[1:]:
        p = f32(f32(p * u2) + c)
    p = f32(f32(p * u2) + 1.0)
    lm = f32(f32(u * p) * 2.0)
    return f32(f32(float(e) * LN2) + lm)


def atanf(x):
    """atan x for |x| <= 0.5: one half-angle step, then the series to t^11."""
    h = f32(math.sqrt(f32(f32(x * x) + 1.0)))
    t = f32(x / f32(h + 1.0))
    t2 = f32(t * t)
    p = AT_C[0]
    for c in AT_C[1:]:
        p = f32(f32(p * t2) + c)
    p = f32(f32(p * t2) + 1.0)
    return f32(f32(t * p) * 2.0)


def curve(c1, c2, a):
    """(c1 + c2 a) a"""
    return f32(f32(c1 + f32(c2 * a)) * a)


def finite(u):
    return (u & 0x7F800000) != 0x7F800000


def parse(recs):
    """recs: list of 4-word tuples from record 1 on, to the first empty slot."""
    pts, ends = [], {}
    for w in recs:
        if w[0] == 0xFFFFFFFF:
            break
        part, b2, b3 = (w[0] >> 8) & 0xFF, (w[0] >> 16) & 0xFF, w[0] >> 24
        if b3 == 0xF0:
            if part < 32:
                ends[part] = (w[2], w[3], (w[0] >> 20) & 7)   # settle reading, known value, tolerance code
            continue
        if b3 == 0xF1:              # factory readings (step 6): not a point
            continue
        if b3 == 0xF2:              # drop record (1.02.40): the redone resistor's old part
            ends.pop(part, None)
            continue
        if part >= 32:
            continue
        c = w[0] & 0xFF
        pts.append(dict(c5=c & 7, c6=(c >> 3) & 7, c8=c >> 6, part=part, fi=b2, av16=w[1] & 0xFFFF,
                        ai16=w[1] >> 16, re=u2f(w[2]), im=u2f(w[3])))
    return pts, ends


def ymag(p):
    return f32(lnf(f32(f32(p['re'] * p['re']) + f32(p['im'] * p['im']))) * 0.5)


def yph(p):
    """arg Z or None (re <= 0 or |im| > re / 2)."""
    re, im = p['re'], p['im']
    if not re > 0.0 or abs(im) > f32(re * 0.5):
        return None
    return atanf(f32(im / re))


class QR:
    def __init__(self, n):
        self.n = n
        self.R = [[0.0] * n for _ in range(n)]
        self.z = [0.0] * n

    def add(self, x, y):
        n, R, z = self.n, self.R, self.z
        for i in range(n):
            xi = x[i]
            if xi == 0.0:
                continue
            Ri = R[i]
            r = Ri[i]
            h = f32(math.sqrt(f32(f32(r * r) + f32(xi * xi))))
            c, s = f32(r / h), f32(xi / h)
            for j in range(i, n):
                a, b = Ri[j], x[j]
                Ri[j] = f32(f32(c * a) + f32(s * b))
                x[j] = f32(f32(c * b) - f32(s * a))
            a = z[i]
            z[i] = f32(f32(c * a) + f32(s * y))
            y = f32(f32(c * y) - f32(s * a))

    def solve(self):
        n, R = self.n, self.R
        big = 0.0
        for i in range(n):
            big = max(big, abs(R[i][i]))
        thr = f32(EPS_ID * big)
        b, ok = [0.0] * n, [0] * n
        for i in range(n - 1, -1, -1):
            if abs(R[i][i]) < thr or R[i][i] == 0.0:
                continue
            s = self.z[i]
            for j in range(i + 1, n):
                s = f32(s - f32(R[i][j] * b[j]))
            b[i] = f32(s / R[i][i])
            ok[i] = 1
        return b, ok


D2R = u2f(0x3C8EFA35)          # meas.s CK_D2R
F_OPENDEF, F_1E10 = 0x5368D4A5, 0x501502F9


def cisf(deg):
    """meas.s meas_cis: radians in float32, then single-precision cos / sin (the vendor's routines)."""
    r = f32(deg * D2R)
    return f32(math.cos(r)), f32(math.sin(r))


def co_load(z, th):
    """meas.s co_load of one entry (z[0] t0, z[11] t11, th[0] / th[11] as floats): None (short unusable)
    or (Re Zs, Im Zs, Yo or None)."""
    t0, th0 = z[0], th[0]
    if not math.isfinite(t0) or not (math.isfinite(th0) and abs(th0) <= 180.0):
        return None
    t0 = abs(t0)
    c, sn = cisf(th0)
    zr, zi = f32(t0 * c), f32(t0 * sn)
    t11, th11 = z[11], th[11]
    if (f2u(t11) == F_OPENDEF and f2u(th11) == 0) or f2u(t11) == F_1E10 or not math.isfinite(t11) \
            or not (math.isfinite(th11) and abs(th11) <= 180.0):
        return zr, zi, None
    zo = f32(t11 + t0)
    if not zo >= 1000.0:
        return zr, zi, None
    c, sn = cisf(th11)
    dr, di = f32(f32(zo * c) - zr), f32(f32(zo * sn) - zi)
    m = f32(f32(dr * dr) + f32(di * di))
    if not math.isfinite(m) or m == 0.0:
        return zr, zi, None
    return zr, zi, (f32(dr / m), -f32(di / m))


TAN10 = u2f(0x3E348F0F)     # meas.s CK_TAN10


def co_cap(yo, yn=None):
    """meas.s co_cap: an open further than 10 deg from a pure capacitance keeps |Yo| and takes the loss
    angle t = Re / Im of the neighbour entry's open yn (same level, fi - 1; fi 0: fi 1; 1.02.55) when yn
    passes the 10 deg rule with Re > 0: Yo = |Yo| (t + j) / sqrt(1 + t^2); else (0, |Yo|) (1.02.38)."""
    if yo is None:
        return None
    g, b = yo
    if abs(g) <= f32(TAN10 * b):
        return yo
    m = f32(math.sqrt(f32(f32(g * g) + f32(b * b))))
    if yn is None or not yn[0] > 0.0 or not yn[0] <= f32(TAN10 * yn[1]):
        return 0.0, m
    t = f32(yn[0] / yn[1])
    im = f32(m / f32(math.sqrt(f32(1.0 + f32(t * t)))))
    return f32(im * t), im


def co_nb(fi):
    """co_cap's neighbour entry of frequency index fi."""
    return fi - 1 if fi > 0 else 1


def fixture(table, cs=None):
    """fit.s fit_fix (1.02.36) for a user table (0x5A0 bytes at V_CAL_COPY, Kelvin set in use): ->
    function (point, comp, y) -> y without the clips. cs: {fi: co_load result} taken from the firmware
    (the vendor's cosine / sine can differ from math.cos / sin by 1 ulp; test_own_fit passes them so the
    body compares byte for byte)."""
    sets = dict(cs) if cs is not None else {}
    for fi in ((0, 1, 2, 3, 4) if table and cs is None else ()):
        off = 0x90 * fi + 0x30
        sets[fi] = co_load(struct.unpack_from('<12f', table, off), struct.unpack_from('<12f', table, off + 0x2D0))

    def fix(p, comp, y):
        cs = sets.get(p['fi'])
        if cs is None:
            return y
        zr, zi, yo = cs
        nb = sets.get(co_nb(p['fi']))
        yo = co_cap(yo, nb[2] if nb else None)   # fit_fix calls co_cap after co_act / co_kel (1.02.38, 1.02.55)
        r = f32(math.sqrt(f32(f32(p['re'] * p['re']) + f32(p['im'] * p['im']))))
        if not r > 0.0:
            return y
        dr, di = 1.0, 0.0
        if yo is not None:
            dr, di = f32(1.0 + f32(r * yo[0])), f32(r * yo[1])
        m = f32(f32(dr * dr) + f32(di * di))
        wr, wi = f32(dr / m), -f32(di / m)
        qr, qi = f32(f32(zr / r) + wr), f32(f32(zi / r) + wi)
        if not (qr > 0.0 and qr < 2.0) or not abs(qi) <= f32(qr * 0.5):
            return y
        if comp == 0:
            t = f32(lnf(f32(f32(qr * qr) + f32(qi * qi))) * 0.5)
        else:
            t = atanf(f32(qi / qr))
        return f32(y - t)
    return fix


def links_of(recs):
    """Parts whose end record has flags bit 2 (a link part, 1.02.57: own 1 kHz phase constant)."""
    lk = set()
    for w in recs:
        if w[0] == 0xFFFFFFFF:
            break
        part = (w[0] >> 8) & 0xFF
        if w[0] >> 24 == 0xF0 and part < 32 and (w[0] >> 18) & 1:
            lk.add(part)
    return lk


NZC = tuple(f32(1.76e-6 * r) for r in (100, 1e3, 1e4, 1e5))     # 16 x 1.1e-7 R[c8] (fit.s fit_nz)
W150, HF = f32(1 / 150e-6 ** 2), f32(0.04)


def weight(p):
    """fit.s fit_wt (1.02.76): 1 / (1 + (predicted noise / 150 ppm)^2), the noise / 5 from 10 kHz up."""
    nz = f32(f32(NZC[p['c8']] * float(1 << p['c6'])) / float(max(p['ai16'], 1)))
    s = f32(f32(nz * nz) * W150)
    if p['fi'] in (3, 4, 7, 8, 9, 10, 13, 14):
        s = f32(s * HF)
    return f32(1.0 / f32(s + 1.0))


def fit(recs, sections=None, table=None, cs=None):
    """-> dict(body=bytes or None, why=..., P, g, gk, sets). sections: {id: body bytes} of the active
    record to copy (ids 2..5). table: the user table at V_CAL_COPY (0x5A0 bytes) for fit_fix, None =
    no usable short (rows unchanged); cs: see fixture()."""
    fix = fixture(table, cs)
    pts, ends = parse(recs)
    links = links_of(recs)
    lnz0 = {}
    for p in pts:
        if p['fi'] == 2 and p['part'] not in lnz0:
            lnz0[p['part']] = ymag(p)
    U = sorted(set(ends) & set(lnz0))
    if not U:
        return dict(body=None, why='none')
    P = {}
    sets = {}
    ranges = {}
    out = dict(sets=sets, ranges=ranges)
    for k, (fi, comp, free, curves) in enumerate(PASSES):
        def keep(p):
            if p['part'] not in U or p['fi'] != fi:
                return False
            if comp and yph(p) is None:
                return False
            return True
        sel = [p for p in pts if keep(p)]
        pm = sorted({p['part'] for p in sel})
        cnt5 = [0] * 8
        c6m, zm = 0, 0
        lo5, hi5, lo6, hi6 = [0xFFFF] * 8, [0] * 8, [0xFFFF] * 8, [0] * 8
        for p in sel:
            cnt5[p['c5']] += 1
            c6m |= 1 << p['c6']
            zm |= 1 << (8 * p['c8'] + p['c6'])
            lo5[p['c5']] = min(lo5[p['c5']], p['av16']); hi5[p['c5']] = max(hi5[p['c5']], p['av16'])
            lo6[p['c6']] = min(lo6[p['c6']], p['ai16']); hi6[p['c6']] = max(hi6[p['c6']], p['ai16'])
        if comp == 0 and curves:
            ranges[fi] = (lo5, hi5, lo6, hi6)
        ref = max(range(8), key=lambda c: (cnt5[c], -c))
        cols = {}
        if free:
            for q in pm[1:]:
                cols[('P', q)] = len(cols)
        elif fi == 2 and comp == 1:             # 1 kHz phase: each link part's own constant (fit.s FT_LK)
            for q in pm:
                if q in links:
                    cols[('P', q)] = len(cols)
        elif fi in (3, 4) and any(not lnz0[q] > LN11K for q in pm):   # 10 / 100 kHz: own constants (1.02.76)
            for q in pm:
                if lnz0[q] > LN11K:
                    cols[('P', q)] = len(cols)
        for c in range(8):
            if cnt5[c] and c != ref:
                cols[('nu', c)] = len(cols)
        for i in range(32):
            if (zm >> i) & 1:
                cols[('z', i)] = len(cols)
        if curves:
            for c in range(8):
                if cnt5[c]:
                    cols[('cv', c, 1)] = len(cols); cols[('cv', c, 2)] = len(cols)
            for c in range(8):
                if (c6m >> c) & 1:
                    cols[('ci', c, 1)] = len(cols); cols[('ci', c, 2)] = len(cols)
        n = len(cols)
        if n > NMAX:
            return dict(body=None, why='big', k=k, n=n)
        if not sel:
            if k == 0:
                return dict(body=None, why='none')
            sets[(SLOT[fi], comp)] = dict(nu=[0.0] * 8, z=[0.0] * 32, cv=[(0.0, 0.0)] * 8, ci=[(0.0, 0.0)] * 8,
                                         nuok=0, zok=0, cvok=0, ciok=0)
            continue
        q = QR(n)
        c1k = sets.get((1, comp))
        for p in sel:
            x = [0.0] * n
            if ('P', p['part']) in cols:
                x[cols[('P', p['part'])]] = 1.0
            if ('nu', p['c5']) in cols:
                x[cols[('nu', p['c5'])]] = 1.0
            x[cols[('z', 8 * p['c8'] + p['c6'])]] = 1.0
            av = f32(f32(float(p['av16']) * C16K) - A0)
            ai = f32(f32(float(p['ai16']) * C16K) - A0)
            if curves:
                x[cols[('cv', p['c5'], 1)]] = av
                x[cols[('cv', p['c5'], 2)]] = f32(av * av)
                x[cols[('ci', p['c6'], 1)]] = -ai
                x[cols[('ci', p['c6'], 2)]] = -f32(ai * ai)
            if comp == 0:
                y = ymag(p)
                if not free:
                    y = f32(y - P[p['part']])
            else:
                y = yph(p)
            y = fix(p, comp, y)
            if not curves:
                dv = curve(*c1k['cv'][p['c5']], av) if (c1k['cvok'] >> p['c5']) & 1 else 0.0
                di = curve(*c1k['ci'][p['c6']], ai) if (c1k['ciok'] >> p['c6']) & 1 else 0.0
                y = f32(y - f32(dv - di))
            sw = f32(math.sqrt(weight(p)))
            q.add([f32(v * sw) for v in x], f32(y * sw))
        b, ok = q.solve()
        g = lambda key: (b[cols[key]], ok[cols[key]]) if key in cols else (0.0, 0)
        s = dict(nu=[0.0] * 8, z=[0.0] * 32, cv=[(0.0, 0.0)] * 8, ci=[(0.0, 0.0)] * 8, nuok=0, zok=0, cvok=0, ciok=0)
        for c in range(8):
            if c == ref:
                s['nuok'] |= 1 << c
            else:
                v, o = g(('nu', c))
                if o:
                    s['nu'][c] = v; s['nuok'] |= 1 << c
        for i in range(32):
            v, o = g(('z', i))
            if o:
                s['z'][i] = v; s['zok'] |= 1 << i
        if curves:
            for nm, okn in (('cv', 'cvok'), ('ci', 'ciok')):
                for c in range(8):
                    (v1, o1), (v2, o2) = g((nm, c, 1)), g((nm, c, 2))
                    if o1 and o2:
                        s[nm][c] = (v1, v2); s[okn] |= 1 << c
        sets[(SLOT[fi], comp)] = s
        if free:
            for qn in pm:
                P[qn] = g(('P', qn))[0] if qn != pm[0] else 0.0
            # gauge (owner D1 = G3: known values, else G2 factory readings, else G1)
            kv = [(lnf(u2f(ends[p][1])), p) for p in pm if finite(ends[p][1]) and 9.0 <= u2f(ends[p][1]) <= 2.42e6]
            fv = [(lnf(u2f(ends[p][0])), p) for p in pm if finite(ends[p][0]) and u2f(ends[p][0]) > 0.0
                  and LN100 <= lnz0[p] <= LN1E5]
            if kv:              # 1.02.34: weighted by 1 / u^2 of the tolerance code (fit.s fit_kw)
                gk, acc, ws = 3, 0.0, 0.0
                for v, p in kv:
                    c = ends[p][2]
                    w = KW[c if c <= 4 else 0]
                    kn = u2f(ends[p][1])
                    e = f32(f32(f32(2e-3) / kn) + f32(kn * f32(1e-10)))
                    w = f32(w / f32(f32(1.0) + f32(w * f32(f32(e * e) * f32(3e6)))))
                    acc = f32(acc + f32(w * f32(v - P[p])))
                    ws = f32(ws + w)
                gg = f32(acc / ws)
            elif fv:
                gk = 2
                d = sorted(f32(v - P[p]) for v, p in fv)
                m = len(d)
                gg = d[m // 2] if m & 1 else f32(f32(d[m // 2 - 1] + d[m // 2]) * 0.5)
            else:
                gk, acc = 1, 0.0
                for p in pm:
                    acc = f32(acc + f32(lnz0[p] - P[p]))
                gg = f32(acc / float(len(pm)))
            for p in pm:
                P[p] = f32(P[p] + gg)
            for i in range(32):
                if (s['zok'] >> i) & 1:
                    s['z'][i] = f32(s['z'][i] - gg)
            out.update(P=P, g=gg, gk=gk, fck=fcheck(recs, P, pm))
    out['body'] = build(sets, ranges, sections or {})
    out['why'] = 'ok'
    return out


KW = [f32(8.3333333), 1.0, 4.0, 25.0, 100.0]   # measured (u 0.02 %), 0.1, 0.05, 0.02, 0.01 %: 1 / u^2, u = tol / sqrt 3
T03, T1 = f32(math.log(1.003)), f32(math.log(1.01))
R6, RLN10, L55 = f32(1.0 / 6.0), f32(1.0 / math.log(10.0)), f32(math.log10(5.5))
FCK_N = 16


def fcheck(recs, P, pm):
    """Step 6 (fit.s fit_fcheck): the factory-point list as the FT_FCK bytes (n, checked, skipped,
    0, then FCK_N entries fi, k, part, parts, ppm s32)."""
    ent, cnt = [], [0, 0]

    def one(u, fi, part, gain):
        if gain:
            cnt[1] += 1
            return
        if not finite(u) or not u2f(u) > 0.0:
            return
        cnt[0] += 1
        d = f32(lnf(u2f(u)) - P[part])
        if not abs(d) > (T1 if fi == 4 else T03):
            return
        e = f32(d * R6); e = f32(e + 0.5); e = f32(d * e); e = f32(e + 1.0); e = f32(d * e)
        ppm = int(round(f32(e * 1e6)))
        x = f32(f32(P[part] + LN100) * RLN10)
        k = 1
        if x > 0.0:
            k0 = int(x)
            k = k0 + 1 + (1 if f32(x - float(k0)) >= L55 else 0)
            k = min(k, 10)
        for en in ent:
            if en[0] == fi and en[1] == k:
                if abs(ppm) > abs(en[4]):
                    en[2], en[4] = part, ppm
                en[3] += 1
                return
        if len(ent) < FCK_N:
            ent.append([fi, k, part, 1, ppm])

    for w in recs:
        if w[0] == 0xFFFFFFFF:
            break
        part, tag = (w[0] >> 8) & 0xFF, w[0] >> 24
        if part >= 32 or part not in pm:
            continue
        if tag == 0xF0:
            one(w[2], 2, part, (w[0] >> 17) & 1)
        elif tag == 0xF1:
            for j, fi in enumerate((3, 4, 0)):
                one(w[1 + j], fi, part, (w[0] >> j) & 1)
    b = bytes([len(ent), cnt[0], cnt[1], 0]) + b''.join(struct.pack('<4Bi', *e) for e in ent)
    return b + bytes(4 + 8 * FCK_N - len(b))


def cexp(vr, vi):
    """ocal_cexp: 1 + v + .. + v^7 / 5040 by Horner (c7 real), as ocal.s."""
    c = [f32(1.0 / math.factorial(k)) for k in range(8)]
    pr, pi = f32(c[6] + f32(vr * c[7])), f32(vi * c[7])
    for k in (5, 4, 3, 2, 1, 0):
        qr = f32(f32(vr * pr) - f32(vi * pi))
        qi = f32(f32(vr * pi) + f32(vi * pr))
        pr, pi = f32(c[k] + qr), qi
    return pr, pi


def factor_ok(re, im):
    if not (math.isfinite(re) and math.isfinite(im)) or not re > 0.0:
        return False
    r2 = f32(re * re)
    m = f32(f32(im * im) + r2)
    return 0.25 <= m <= 4.0 and f32(r2 * 4.0) >= m


def build(sets, ranges, sections):
    gsrc = (0, 0, 1, 2, 3, 0)          # GAIN fi -> slot
    osrc = (1, 1, 1, 2, 3, 1)          # OFFS fi -> slot of its curves
    rsrc = (2, 2, 2, 3, 4, 2)          # OFFS fi -> fi of its amplitude ranges
    gain = b''
    both = []
    for f in range(6):
        m, ph = sets[(gsrc[f], 0)], sets[(gsrc[f], 1)]
        zm, zp, nm, np_ = m['zok'], ph['zok'], m['nuok'], ph['nuok']
        ent = []
        for i in range(40):
            bit = i if i < 32 else i - 32
            mm, pp = (zm, zp) if i < 32 else (nm, np_)
            if ((mm | pp) >> bit) & 1:
                vm = m['z'][i] if i < 32 else m['nu'][bit]
                vp = ph['z'][i] if i < 32 else ph['nu'][bit]
                vm = vm if (mm >> bit) & 1 else 0.0
                vp = vp if (pp >> bit) & 1 else 0.0
                er, ei = cexp(-vm, -vp)
                if factor_ok(er, ei):
                    ent.append((er, ei)); continue
                if i < 32:
                    zm &= ~(1 << bit); zp &= ~(1 << bit)
                else:
                    nm &= ~(1 << bit); np_ &= ~(1 << bit)
            ent.append((1.0, 0.0))
        gain += struct.pack('<IIBBH', zm, zp, nm, np_, 0) + b''.join(struct.pack('<ff', *e) for e in ent)
        both.append((zm & zp, nm & np_))
    offs = struct.pack('<I', 0x0000020F) + b''.join(struct.pack('<f', a) for a in NODES)
    for f in range(6):
        m, ph = sets[(osrc[f], 0)], sets[(osrc[f], 1)]
        zb, nb = both[f]
        c6z = 0
        for c8 in range(4):
            c6z |= (zb >> (8 * c8)) & 0xFF
        lo5, hi5, lo6, hi6 = ranges.get(rsrc[f], ([0] * 8, [0] * 8, [0] * 8, [0] * 8))
        mv, mi = m['cvok'] & nb, m['ciok'] & c6z
        ents = []
        for e in range(16):
            c = e & 7
            V = e < 8
            lo, hi = (lo5[c], hi5[c]) if V else (lo6[c], hi6[c])
            on = ((mv if V else mi) >> c) & 1 and lo < hi
            if not on:
                if V:
                    mv &= ~(1 << c)
                else:
                    mi &= ~(1 << c)
                ents.append(b'\0' * 60)
                continue
            cm = m['cv' if V else 'ci'][c]
            okp = ((ph['cvok' if V else 'ciok']) >> c) & 1
            cp = ph['cv' if V else 'ci'][c] if okp else (0.0, 0.0)
            nodes = b''
            for kk in range(15):
                if kk == 2:
                    continue
                si = kk if kk < 2 else kk - 1
                sc = 1e6 if si <= 3 else 1e5
                vals = []
                for cc in (cm, cp):
                    v = f32(curve(cc[0], cc[1], NODE_AV[kk]) * sc)
                    v = max(-30000, min(30000, int(round(v))))
                    vals.append(v)
                nodes += struct.pack('<hh', *vals)
            ents.append(struct.pack('<HH', lo, hi) + nodes)
        valid = 1 if (mv | mi) else 0
        offs += struct.pack('<BBBB', valid, mv, mi, 0) + b''.join(ents)
    body = struct.pack('<HH', 0, 32) + META_NOTE.ljust(32, b'\0')[:0] + struct.pack('<I', 0) + META_NOTE.ljust(28, b'\0')
    body += struct.pack('<HH', 1, len(gain)) + gain
    for sid in (2, 3, 4, 5):
        if sid in sections:
            body += struct.pack('<HH', sid, SEC_LEN[sid]) + sections[sid]
    body += struct.pack('<HH', 6, len(offs)) + offs
    return body
