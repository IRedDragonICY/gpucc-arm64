#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define N_BODIES 192
#define BASE_STEPS 20

static volatile uint64_t g_seed = 0xD6E8FEB86659FD93ULL;
static volatile uint64_t g_sink = 0;

typedef struct {
    double x;
    double y;
    double z;
} Vec3;

typedef struct {
    Vec3 pos;
    Vec3 vel;
    double mass;
} Body;

static uint64_t dbl_bits(double d) {
    uint64_t u = 0;
    memcpy(&u, &d, sizeof(u));
    return u;
}

static inline Vec3 vec3_make(double x, double y, double z) {
    Vec3 v;
    v.x = x;
    v.y = y;
    v.z = z;
    return v;
}

static inline Vec3 vec3_add(Vec3 a, Vec3 b) {
    return vec3_make(a.x + b.x, a.y + b.y, a.z + b.z);
}

static inline Vec3 vec3_sub(Vec3 a, Vec3 b) {
    return vec3_make(a.x - b.x, a.y - b.y, a.z - b.z);
}

static inline Vec3 vec3_scale(Vec3 a, double s) {
    return vec3_make(a.x * s, a.y * s, a.z * s);
}

static inline Vec3 vec3_mad(Vec3 acc, Vec3 dir, double s) {
    Vec3 scaled = vec3_scale(dir, s);
    return vec3_add(acc, scaled);
}

static inline double vec3_dot(Vec3 a, Vec3 b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

static inline Vec3 pair_interaction(Vec3 pi, Vec3 pj, double mj) {
    Vec3 d = vec3_sub(pj, pi);
    double r2 = vec3_dot(d, d) + 1.5;
    double inv_r2 = 1.0 / r2;
    double inv_r4 = inv_r2 * inv_r2;
    return vec3_scale(d, mj * inv_r4);
}

__attribute__((noinline))
static void physics_step(Body *bodies, int n, double dt) {
    Vec3 accels[N_BODIES];
    for (int i = 0; i < n; i++) {
        Vec3 pi = bodies[i].pos;
        /* Harmonic restoring force toward origin keeps system bounded */
        Vec3 f = vec3_scale(pi, -0.03125);
        for (int j = 0; j < n; j++) {
            if (j == i) continue;
            Vec3 df = pair_interaction(pi, bodies[j].pos, bodies[j].mass);
            f = vec3_add(f, df);
        }
        accels[i] = f;
    }

    for (int i = 0; i < n; i++) {
        Vec3 v_damped = vec3_scale(bodies[i].vel, 0.9921875);
        Vec3 v_next = vec3_mad(v_damped, accels[i], dt);
        Vec3 p_next = vec3_mad(bodies[i].pos, v_next, dt);
        bodies[i].vel = v_next;
        bodies[i].pos = p_next;
    }
}

__attribute__((noinline))
static uint64_t run_bench(int steps, uint64_t seed) {
    Body bodies[N_BODIES];
    uint64_t st = seed;

    for (int i = 0; i < N_BODIES; i++) {
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        double px = (double)((int32_t)((st >> 40) & 0xFFULL) - 128) * 0.03125;
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        double py = (double)((int32_t)((st >> 40) & 0xFFULL) - 128) * 0.03125;
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        double pz = (double)((int32_t)((st >> 40) & 0xFFULL) - 128) * 0.03125;
        bodies[i].pos = vec3_make(px, py, pz);
        bodies[i].vel = vec3_make(py * 0.125, -px * 0.125, pz * 0.0625);
        bodies[i].mass = 0.25 + (double)(i & 7) * 0.0625;
    }

    for (int s = 0; s < steps; s++) {
        physics_step(bodies, N_BODIES, 0.015625);
    }

    uint64_t acc = 0x9E3779B97F4A7C15ULL ^ seed;
    for (int i = 0; i < N_BODIES; i++) {
        acc ^= dbl_bits(bodies[i].pos.x) + 0x9E3779B97F4A7C15ULL + (acc << 6) + (acc >> 2);
        acc ^= dbl_bits(bodies[i].pos.y) + 0x9E3779B97F4A7C15ULL + (acc << 6) + (acc >> 2);
        acc ^= dbl_bits(bodies[i].pos.z) + 0x9E3779B97F4A7C15ULL + (acc << 6) + (acc >> 2);
        acc ^= dbl_bits(bodies[i].vel.x) ^ dbl_bits(bodies[i].vel.y) ^ dbl_bits(bodies[i].vel.z);
    }
    return acc;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int steps = BASE_STEPS / div;
    if (steps < 1) steps = 1;

    uint64_t csum = run_bench(steps, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x0E017DA1C083243FULL;
    const uint64_t expected_quick = 0x96BD18B0DB06F968ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL sroa_vec3_physics: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL sroa_vec3_physics(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH sroa_vec3_physics checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
