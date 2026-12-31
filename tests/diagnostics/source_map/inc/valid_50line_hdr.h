/* Valid 55-line C99 header to verify main .c line/col are unshifted */
#ifndef VALID_50LINE_HDR_H
#define VALID_50LINE_HDR_H

#define HDR_CONST_A 10
#define HDR_CONST_B 20
#define HDR_SUM(x, y) ((x) + (y))

typedef struct HdrPoint {
    int x;
    int y;
} HdrPoint;

typedef struct HdrRect {
    HdrPoint origin;
    int width;
    int height;
} HdrRect;

typedef enum HdrColor {
    HDR_RED = 0,
    HDR_GREEN = 1,
    HDR_BLUE = 2
} HdrColor;

static int hdr_point_sum(HdrPoint p) {
    int acc = p.x;
    acc += p.y;
    return acc;
}

static int hdr_rect_area(HdrRect r) {
    int w = r.width;
    int h = r.height;
    return w * h;
}

static int hdr_clamp(int v, int lo, int hi) {
    if (v < lo) {
        return lo;
    }
    if (v > hi) {
        return hi;
    }
    return v;
}

static int hdr_color_weight(HdrColor c) {
    switch (c) {
    case HDR_RED:   return 1;
    case HDR_GREEN: return 2;
    case HDR_BLUE:  return 3;
    default:        return 0;
    }
}

#endif
