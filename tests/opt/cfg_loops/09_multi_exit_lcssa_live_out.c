// Multi-exit loops (`break`, early `return`, `goto out`) updating live-out accumulators & outputs.
// Catches missing LCSSA phi / register-promoted spill flush on non-latch exits!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct ExitState {
    int     exit_kind;
    int     stop_idx;
    int64_t acc_a;
    int64_t acc_b;
    int64_t acc_c;
};

__attribute__((noinline))
static int64_t multi_exit_search(const int *arr, int n, int break_tok,
                                 int goto_tok, int ret_tok, struct ExitState *out) {
    int64_t a = 10;
    int64_t b = 20;
    int64_t c = 30;
    int last_i = -1;
    int kind = 0;

    for (int i = 0; i < n; ++i) {
        int v = arr[i];
        a += (int64_t)v * 3;
        b ^= (int64_t)(v + i * 7);
        c += a - b;
        last_i = i;

        if (v == ret_tok) {
            out->exit_kind = 3;
            out->stop_idx = i;
            out->acc_a = a;
            out->acc_b = b;
            out->acc_c = c;
            return a + b * 2 + c * 3 + 999;
        }
        if (v == goto_tok) {
            kind = 2;
            goto finish_goto;
        }
        if (v == break_tok) {
            kind = 1;
            break;
        }
    }

    out->exit_kind = kind;
    out->stop_idx = last_i;
    out->acc_a = a;
    out->acc_b = b;
    out->acc_c = c;
    return a + b + c;

finish_goto:
    a += 500;
    out->exit_kind = kind;
    out->stop_idx = last_i;
    out->acc_a = a;
    out->acc_b = b;
    out->acc_c = c;
    return a - b + c;
}

int main(void) {
    int s = g_seed;
    int arr[16];
    for (int i = 0; i < 16; ++i) arr[i] = (i + 1) * 10 * s;

    struct ExitState st;
    uint64_t cks = 0;

    // 1. Normal completion (no token matched)
    int64_t r_norm = multi_exit_search(arr, 16, -1, -2, -3, &st);
    if (st.exit_kind != 0 || st.stop_idx != 15) {
        printf("FAIL 09_multi_exit_lcssa_live_out normal kind=%d idx=%d\n", st.exit_kind, st.stop_idx);
        return 1;
    }
    cks ^= (uint64_t)r_norm + (uint64_t)st.acc_c;

    // 2. Break at index 6 (val 70)
    int64_t r_brk = multi_exit_search(arr, 16, 70, -2, -3, &st);
    if (st.exit_kind != 1 || st.stop_idx != 6) {
        printf("FAIL 09_multi_exit_lcssa_live_out break kind=%d idx=%d\n", st.exit_kind, st.stop_idx);
        return 2;
    }
    cks ^= ((uint64_t)r_brk << 7) + (uint64_t)st.acc_a;

    // 3. Goto at index 9 (val 100)
    int64_t r_goto = multi_exit_search(arr, 16, 140, 100, -3, &st);
    if (st.exit_kind != 2 || st.stop_idx != 9) {
        printf("FAIL 09_multi_exit_lcssa_live_out goto kind=%d idx=%d\n", st.exit_kind, st.stop_idx);
        return 3;
    }
    cks ^= ((uint64_t)r_goto << 13) + (uint64_t)st.acc_b;

    // 4. Early return at index 4 (val 50)
    int64_t r_ret = multi_exit_search(arr, 16, 140, 100, 50, &st);
    if (st.exit_kind != 3 || st.stop_idx != 4) {
        printf("FAIL 09_multi_exit_lcssa_live_out ret kind=%d idx=%d\n", st.exit_kind, st.stop_idx);
        return 4;
    }
    cks ^= ((uint64_t)r_ret << 19) + (uint64_t)st.acc_c;

    printf("OK 09_multi_exit_lcssa_live_out checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
