# Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
"""eng_plan.py - the rule of firmware/own/eng_freq.c in Python: which samples, periods and generator table make a frequency (wave, made).
plan, order: the rule before it (2026-12-23), which chose the plans of the FREQ key and of the calibration; test_own_freq.py checks that they are still the same."""
import math, os, struct

CLOSE = os.environ.get('NE_CLOSE') == '1'                    # True: the rule up to 1.02.89 (eng.h NE_O_CLOSE), for what was recorded with it; also P.CLOSE = True

FINE = int(os.environ.get('NE_FINE', 0))                     # Hz, 0 = off: eng.h NE_O_FINE, dense() up to there with 4 conversions a stair; also P.FINE = 1000
EVEN = os.environ.get('NE_EVEN') == '1'                      # eng.h NE_O_EVEN: even(), what the firmware does by itself since 29 Dec 2026; also P.EVEN = True


def order(n, s):
    return next(j for j in range(1, s + 1) if (j * n) % s in (0, 2, s - 2))


def plan(f):
    f = min(max(f, 20), 100000)
    p0 = (72000000 + f // 2) // f
    kk, k = min(-(-f // 4500), 16), 1
    while k < kk:
        k *= 2
    q, s = 64 // k, 128 // k
    if k == 16:
        k, q, s = 20, 16, 32
    need = min(900000 // f, 20000) if s >= 32 and k < 16 else 0
    pa = p0 // q * q
    pb = pa + q
    for _ in range(200):
        if p0 - pa <= pb - p0:
            P, pa = pa, pa - q
        else:
            P, pb = pb, pb + q
        if k == 1 and P // 64 >= 450 and all(P // 64 % a for a in range(225, 451)):
            continue                                        # no sampling at 320 .. 640 kS/s (ne_many)
        for lo, hi in ((12, 180), (181, 625 if k == 1 else 0)):
            for n in range(min(hi, P // 20), lo - 1, -1):
                if P % n or P // n > 65536:
                    continue
                if need:
                    j = order(n, s)
                    if j >= 5 and j * n >= need:
                        return n, k, P
                elif all((j * n) % s not in (0, 2, s - 2) for j in range(1, 5) if not (s <= 8 and j % 2 == 0)):
                    return n, k, P


f32 = lambda x: struct.unpack('<f', struct.pack('<f', x))[0]
FIXED = (20, 50, 60, 100, 120, 1000, 10000, 20000, 30000, 50000, 69231, 100000)     # the FREQ key's and the calibrated ones
TICK = 144e6
SHORT = 28800                                               # ticks from interrupt to interrupt at least: 5000 a second
ALONE = 560                                                 # up to so many ticks a sample is not averaged of more
SPIKES = 36000                                              # ticks a batch at least up to 9 kHz, where every one is searched for spikes
SLOW = 640                                                  # ticks a sample at most: 225 kS/s
NEAR, AROUND, GAP = 0.5, 32, 64                             # Hz: near enough; lengths tried on both sides; ticks between two conversions at least
THIN = 5000                                                 # averaged samples: the first echo that lands on their own rate, periods a batch at most asked


def fixed(f):
    """The plan of these twelve, as plan() above always gave it: n, k = samples, periods in a batch; a = ticks between two of the samples, many = averaged into one; m = entries, per = periods of the table."""
    n, k, P = plan(f)
    mp = next((m for m in (4, 2, 1) if k % m == 0 and m * n <= 180), 1)
    if mp > 1 and not any(lands(x, 128, k) for b in range(2, n // 2 + 1) for x in (b * k, (n - b) * k, (n + b) * k)):
        mp = 1                                              # nothing to cancel: one period
    return dict(n=128, k=k, a=k * P // 64, d=0, many=many(128, k, k * P // 64), m=mp * n, per=mp)


def lands(x, n, k):
    return x % n in (k, n - k)


def many(n, k, a):
    return next((a // s for s in range(28800 // n, 451) if s < a and a % s == 0), 1) if k == 1 and a > ALONE else 1


def first(mod, k, m, lim):
    """The first echo of the table's steps that lands on the reading, periods a batch (m entries a batch); lim = none below."""
    x = j = 0
    while j < lim:
        j += m
        x = (x + m) % mod
        if x in (0, 2 * k, mod - 2 * k):
            return j
    return lim


def search(f):
    """eng_freq.c nf_search: any other frequency."""
    best, w = 1e9, None
    for n in range(128, 63, -4):
        for k in range(max(1, f // 5100), min(40, f // 2200 + 1) + 1):
            g = math.gcd(n, k)
            if n // g < 32 or n // g % 4:
                continue
            a0 = int(f32(f32(f32(TICK) * k) / f32(float(n) * f)))
            for a in range(a0 - 1, a0 + 3):
                s = a // many(n, k, a)
                if not 225 <= s <= SLOW or n * s < SHORT or f <= 9000 and n * a < SPIKES:
                    continue
                e = abs(f32(f32(f32(f32(TICK) * k) / f32(n * a)) - f))
                if e >= best:
                    continue
                m = table(f, n, k, n * a, a // s)
                if m:
                    best, w = e, dict(n=n, k=k, a=a, d=0, many=a // s, m=m, per=k)
    return w if best <= NEAR else free(f, w, best)


def free(f, w, best):
    """eng_freq.c nf_free: the k periods last d ticks longer than the samples."""
    least = 1 << 32
    for k in range(max(1, f // 5100), min(40, f // 2200 + 1) + 1):
        c = f32(f32(TICK) * k)
        mid = int(f32(f32(c / f) + 0.5))
        for t in range(mid - AROUND, mid + AROUND + 1):
            e = abs(f32(f32(c / t) - f))
            if t < (SPIKES if f <= 9000 else SHORT) or (e > NEAR if best <= NEAR else e >= best) or not any(t % m == 0 for m in range(100, min(625, t // 40) + 1)):
                continue
            for n in range(128, 63, -4):
                g = math.gcd(n, k)
                a = (t + n // 2) // n
                s, d = a // many(n, k, a), t - n * a
                if n // g < 32 or n // g % 4 or not 225 <= s <= SLOW or n * s < SHORT or f <= 9000 and n * a < SPIKES or 7 * s // 16 + d < GAP or e <= NEAR and abs(d) * k >= least:
                    continue
                m = table(f, n, k, t, a // s)
                if m:
                    best, w = e, dict(n=n, k=k, a=a, d=d, many=a // s, m=m, per=k)
                    if e > NEAR:
                        break
                    least = abs(d) * k
    return w


def table(f, n, k, t, many):
    """eng_freq.c nf_table: the most entries that leave no echo on the reading, 0 = none."""
    lim, near = min(20000000 // f * k, 100000), min(900000 // f, THIN)
    for m in range(min(625, t // 40), max(12 * k, 100) - 1, -1):
        if t % m == 0 and first(n * many, k, m, lim) >= lim and (many == 1 or first(n, k, m, near) >= near):
            return m
    return 0


def apart(t):
    """eng_freq.c ne_apart: so many conversions averaged into one of t ticks that they are 8 .. 11.8 us apart, 0 = not possible."""
    return next((q for q in range(max(-(-t // 1700), 1), t // 1152 + 1) if t % q == 0), 0)


def aim(f):
    """eng_freq.c nf_apart: ticks between two conversions that dense() aims at."""
    return min(max(57600 // f, 150), 240) if FINE else 240


def off(f):
    """NF_DENSE_OFF."""
    return 15


def as_started():
    """The rule the firmware has after a start (eng.h NE_O_START). Not the default here: older data was taken without it."""
    global EVEN
    EVEN = True


def spread(t, f):
    """eng_freq.c ne_dense: so many conversions averaged into one of t ticks that they are as near aim(f) apart as they can be, 0 = not possible."""
    return next((t // s for d in range(off(f) + 1) for s in (aim(f) - d, aim(f) + d) if s >= 147 and t % s == 0), 0)


def dense(f):
    """eng_freq.c nf_dense: up to 360 Hz about 1.67 us from conversion to conversion and 550 entries a period at least; exact frequencies first."""
    lim, near = min(20000000 // f, 100000), f32(.001)
    while near < 4:
        best, w = 0xFFFF, None
        for n in range(128, 63, -4):
            a0 = int(f32(f32(TICK) / f32(float(n) * f)))
            for q in range(max(a0 // (aim(f) + off(f)), 1), a0 // (aim(f) - off(f)) + 2):
                for a in (a0 // q * q, a0 // q * q + q):
                    t, many = n * a, spread(a, f)
                    if not a or not many or abs(f32(f32(f32(TICK) / f32(t)) - f)) > near:
                        continue
                    away = abs(a // many - aim(f))
                    for m in range(625, 549, -1):
                        if away + (625 - m) // 8 >= best:
                            break
                        if t % m == 0 and not (many > 1 and n // math.gcd(n, m) < 8) and first(16 * n * many, 1, m, lim) >= lim:     # nf_lands
                            best, w = away + (625 - m) // 8, dict(n=n, k=1, a=a, d=0, many=many, m=m, per=1)
        if w:
            return w
        near = f32(.1) if near < f32(.1) else f32(2 * near)


def evenly(t):
    """eng_freq.c ne_even: so many conversions averaged into one of t ticks that they are as near 300 apart as they can be."""
    return next((t // s for d in range(36) for s in (300 - d, 300 + d) if t % s == 0), 0)


def even_pass(f, near, low):
    """eng_freq.c nf_even_pass, whole numbers only: the same plan at every whole Hz (eng_wave.py)."""
    best, w, clock = 1 << 32, None, 144000000
    most, far = min(clock // (48 * f), 625), 20000000 // f
    for per in range(1, 30):
        if low * per > 625:
            break
        full = most * per
        for m in range(min(clock * per // (48 * f), 625), low * per - 1, -1):
            few = 10000 * (full - m) // full if m < full else 0
            if few >= best:
                break
            q = (clock * per + f * m // 2) // (f * m)
            length = q * m
            off = abs(clock * per - f * length)
            if q < 48 or off > near * length:
                continue
            c, k, t = few + 125 * off // (length // 4), per, length
            while c < best and k <= 29 and (k == 1 or t <= 128 * 335):
                lim = min(far * k, 100000)
                for n in range(128, 63, -4) if t >= clock // 7000 else ():
                    a, g = (t + n // 2) // n, math.gcd(n, k)
                    d = t - n * a
                    if abs(d) > 63 or a < 265 or n // g < 32 or n // g % 4:
                        continue
                    many = 1 if a <= 335 else evenly(a) if k == 1 else 0
                    if not many:
                        continue
                    x = a // many
                    cost = c + 100 * abs(x - 300) + (100 + 20 * abs(d) if d else 0)
                    if cost >= best or 7 * x // 16 + d < GAP or many > 1 and n // math.gcd(n, m) < 8 or 10 * first(16 * n * many, k, k // per * m, lim) < 3 * lim:
                        continue
                    best, w = cost, dict(n=n, k=k, a=a, d=d, many=many, m=m, per=per)
                k, t = k + per, t + length
    return w


def even(f):
    """eng_freq.c nf_even: 2.083 us between the conversions of a period and 48 ticks an entry at every frequency, within 2 Hz of it (4 where there is nothing), entries enough for the choice of the gains (nm_peak)."""
    low = min(1350000 // f, 590)
    return even_pass(f, 2, low) or even_pass(f, 4, low)


def wait(f, near=NEAR):
    """eng_freq.c nf_wait: up to 9 kHz the conversions far apart, the most entries a period, at most near Hz off."""
    c, w = [], None
    for k in range(1, 16):
        for n in range(128, 63, -4):
            g = math.gcd(n, k)
            a0 = int(f32(f32(f32(TICK) * k) / f32(float(n) * f))) - 1
            if n // g < 32 or n // g % 4:
                continue
            for a in range(max(a0, 1152), a0 + 4):
                t, q, e = n * a, apart(a), abs(f32(f32(f32(f32(TICK) * k) / f32(n * a)) - f))
                if not q or k > 1 and (q > 1 or t > 288000) or e > near:
                    continue
                lim = min(20000000 // f * k, 100000)
                m = next((m for m in range(min(625, t // 40), 64 * k - 1, -1) if t % m == 0 and first(16 * n * q, k, m, lim) >= lim), 0)
                if m:
                    c.append((m // k, e, dict(n=n, k=k, a=a, d=0, many=q, m=m, per=k)))
    most = max((x[0] for x in c), default=0)
    best = 1e9
    for s, e, x in c:
        if s >= most - most // 10 and e < best:
            best, w = e, x
    return w


def wave(f):
    f = min(max(f, 20), 100000)
    w = even(f) if EVEN and not CLOSE else None
    if w:
        return w
    w = None if CLOSE or f > max(360, FINE) else dense(f)
    if w:
        return w
    for near in () if CLOSE or f > 9000 else [NEAR * j for j in range(1, 9)]:
        w = wait(f, near)
        if w:
            return w
    return fixed(f) if f in FIXED else search(f)


def made(f):
    w = wave(f)
    return TICK * w['k'] / (w['n'] * w['a'] + w['d'])
