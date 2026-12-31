// Non-restrict overlapping array shifts (a[i] = a[i+1], backward shift, overlapping copy).
// Catches illegal SIMD vectorization or forward/backward loop direction mis-optimization.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static void shift_left_one(int32_t *dst, const int32_t *src, int n) {
    // Caller passes dst = buf, src = buf + 1 (overlapping!)
    for (int i = 0; i < n; ++i) {
        dst[i] = src[i] + 1;
    }
}

__attribute__((noinline))
static void shift_right_k(int32_t *buf, int n, int k) {
    for (int i = n - 1; i >= k; --i) {
        buf[i] = buf[i - k] ^ 0x13;
    }
}

__attribute__((noinline))
static void propagate_prefix_sum(int64_t *dst, const int64_t *src, int n) {
    // Caller passes dst = arr + 1, src = arr (loop-carried overlap!)
    for (int i = 0; i < n; ++i) {
        dst[i] = dst[i] + src[i];
    }
}

int main(void) {
    int s = g_seed;
    int32_t buf[33];
    int32_t ref[33];
    for (int i = 0; i < 33; ++i) {
        buf[i] = (i * 7 + 3) * s;
        ref[i] = buf[i];
    }

    shift_left_one(buf, buf + 1, 32);
    for (int i = 0; i < 32; ++i) ref[i] = ref[i + 1] + 1;

    shift_right_k(buf, 33, 3);
    for (int i = 32; i >= 3; --i) ref[i] = ref[i - 3] ^ 0x13;

    for (int i = 0; i < 33; ++i) {
        if (buf[i] != ref[i]) {
            printf("FAIL 08_overlapping_array_shifts i=%d got=%d exp=%d\n", i, buf[i], ref[i]);
            return 1;
        }
    }

    int64_t seq[24], seq_ref[24];
    for (int i = 0; i < 24; ++i) {
        seq[i] = (int64_t)(i + 1);
        seq_ref[i] = (int64_t)(i + 1);
    }
    propagate_prefix_sum(seq + 1, seq, 23);
    for (int i = 0; i < 23; ++i) seq_ref[i + 1] = seq_ref[i + 1] + seq_ref[i];

    uint64_t cks = 0;
    for (int i = 0; i < 24; ++i) {
        if (seq[i] != seq_ref[i]) {
            printf("FAIL 08_overlapping_array_shifts prefix i=%d got=%lld exp=%lld\n",
                   i, (long long)seq[i], (long long)seq_ref[i]);
            return 2;
        }
        cks = cks * 257ULL + (uint64_t)seq[i];
    }
    for (int i = 0; i < 33; ++i) cks ^= (uint64_t)(uint32_t)buf[i] * (uint64_t)(i + 1);

    printf("OK 08_overlapping_array_shifts checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
