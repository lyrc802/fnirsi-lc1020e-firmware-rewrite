/* Added by lyrc802 (2026): not in zombu4's original; same license; see README.md.
 * eng_draw.c - pictures made of shapes instead of pixels: boxes with round corners, dashed borders,
 * slanted sides; painted row by row where a stored picture would be unpacked (pics.s own_img_row), so they need no memory.
 *
 * Descriptor: header with bits 8 and 9 (cf 9), the list (numbers of shapes, bottom one first, DR_END), 16 colors b g r a.
 * A shape is an outer box in the edge's color and an inner one (smaller by the border) in the fill's.
 */
#include <stdint.h>
#include "eng.h"

#define DR_END 0xFF             /* end of a list; as a color: nothing painted there */
#define DR_BAR 0xFE             /* the list's first: the settling bar */
#define DR_DASH 1               /* the border in dashes of 5, gaps of 3 */
#define DR_OPEN 2               /* no border at the bottom */
struct dr_shape { uint16_t x, w; uint8_t y, h, r, flags, fill, edge, border; int8_t slant; };    /* slant: narrower by it on both sides at the top (below 0: at the bottom) */
struct dr_tables { uint32_t u[3]; const uint16_t *color; };
extern const struct dr_shape own_shapes[];              /* ampui.s */
extern uint32_t blend_565_0801d974(uint32_t a, uint32_t b, uint32_t share_of_a);    /* FNIRSI's, 0 .. 255 */
int own_draw_row(const uint8_t *img, int32_t x, int32_t y, int32_t n, uint8_t *out);

/* The part of row y (its middle) inside a box: from a to b; nothing: a = b. */
static void dr_span(const struct dr_shape *s, float in, float y, int open, float *a, float *b)
{
    const float h = (float)s->h - (open ? in : 2 * in), r = (float)s->r - in, t = y - (float)s->y - in;
    float d = 0;

    *a = *b = 0;
    if (t < 0 || t > h) return;
    if (s->slant) d = s->slant > 0 ? s->slant * (1 - t / h) : -s->slant * t / h;
    if (r > 0) {
        const float v = t < r ? r - t : !open && t > h - r ? t - h + r : 0;
        d += r - __builtin_sqrtf(r * r - v * v);
    }
    *a = (float)s->x + in + d;
    *b = (float)(s->x + s->w) - in - d;
}

/* How much of pixel x lies between a and b, 0 .. 1. */
static float dr_part(float x, float a, float b)
{
    if (a < x) a = x;
    if (b > x + 1) b = x + 1;
    return b > a ? b - a : 0;
}

static void dr_mix(uint8_t *p, uint32_t c, float k)
{
    c = blend_565_0801d974(c, p[0] | (uint32_t)p[1] << 8, (uint32_t)(k * 255));
    p[0] = (uint8_t)c;
    p[1] = (uint8_t)(c >> 8);
}

/* The settling bar (view.s vw_bar): BAR_N segments of 5 rows, 1 row between; from the bottom one a segment for every
 * 1.31 times the error is above 20 ppm (NM_WANDER, always in it), so the top is 1 %. Red above 0.1 %, yellow, green below 0.01 %. */
#define BAR_N 23
uint32_t own_bar_lit(float e)
{
    uint32_t n = 0;

    for (float t = 2e-5f; n < BAR_N && e > t; t *= 1.3102f) n++;
    return n;
}

static uint32_t dr_bar(int32_t y)               /* the color's number: 0 between, 1 .. 3 lit, 4 .. 6 not */
{
    const int32_t k = BAR_N - 1 - y / 6;

    if (y % 6 == 5) return 0;
    return (k > 13 ? 1U : k > 5 ? 2U : 3U) + (k < (int32_t)NE_W(OWN_ENG + EN_BARN) ? 0U : 3U);
}

/* Row y from x on, n pixels of 3 bytes (color, color, alpha) -> 1. */
int own_draw_row(const uint8_t *img, int32_t x, int32_t y, int32_t n, uint8_t *out)
{
    const uint32_t *dsc = *(const uint32_t *const *)(img + 4);
    const uint16_t *color = (*(const struct dr_tables *const *)(img + 0x24))->color;

    const uint8_t *const list = (const uint8_t *)dsc[1];
    const uint32_t bg = *list == DR_BAR ? color[dr_bar(y)] : color[0];

    for (int32_t i = 0; i < n; i++) {
        out[3 * i] = (uint8_t)bg;
        out[3 * i + 1] = (uint8_t)(bg >> 8);
        out[3 * i + 2] = 255;
    }
    for (const uint8_t *l = list; *l < DR_BAR; l++) {
        const struct dr_shape *s = &own_shapes[*l];
        float a, b, c, d;

        dr_span(s, 0, (float)y + .5f, s->flags & DR_OPEN, &a, &b);
        if (b <= a) continue;
        dr_span(s, s->border, (float)y + .5f, s->flags & DR_OPEN, &c, &d);
        for (int32_t i = (int32_t)a < x ? 0 : (int32_t)a - x; i < n && (float)(x + i) < b; i++) {
            const float px = (float)(x + i), in = dr_part(px, c, d), all = dr_part(px, a, b);
            const int32_t at = 2 * (x + i) + 1 - 2 * s->x - s->w;

            if (s->edge != DR_END && (!(s->flags & DR_DASH) || ((((at < 0 ? -at : at) >> 1) + y - s->y) & 7) < 5)) dr_mix(out + 3 * i, color[s->edge], s->fill == DR_END ? all - in : all);
            if (s->fill != DR_END) dr_mix(out + 3 * i, color[s->fill], in);
        }
    }
    return 1;
}
