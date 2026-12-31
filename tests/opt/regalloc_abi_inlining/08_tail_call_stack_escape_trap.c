// Tail-Call Optimization (TCO) Stack-Escape Trap:
// `escape_tail` passes a pointer to its own local stack frame (`buf`) to `consume_ptr` in tail position!
// `consume_ptr` MUST NOT be tail-called (reusing `escape_tail`'s stack frame), because `consume_ptr`
// allocates its own stack locals and calls `scrub_frame()`, which would overwrite `buf` if TCO fired!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;
static const int *g_Indirect_escaped = NULL;

__attribute__((noinline))
static int64_t scrub_deep_stack(int depth, int fill) {
    int64_t scratch[16];
    for (int i = 0; i < 16; ++i) {
        scratch[i] = (int64_t)(fill * 100 + i + depth);
    }
    if (depth > 1) {
        return scratch[0] + scrub_deep_stack(depth - 1, fill + 1);
    }
    int64_t s = 0;
    for (int i = 0; i < 16; ++i) s += scratch[i];
    return s;
}

__attribute__((noinline))
static int consume_ptr(const int *p, int n) {
    int64_t noise = scrub_deep_stack(4, 99);
    int sum = (noise == 0) ? -1 : 0;
    for (int i = 0; i < n; ++i) {
        sum += p[i] * (i + 1);
    }
    return sum;
}

__attribute__((noinline))
static int escape_tail_direct(int s) {
    int buf[8];
    for (int i = 0; i < 8; ++i) {
        buf[i] = (i + 1) * s;
    }
    // Syntactically in tail position, MUST NOT be tail-call-eliminated!
    return consume_ptr(buf, 8);
}

__attribute__((noinline))
static void save_indirect_ptr(const int *p) {
    g_Indirect_escaped = p;
}

__attribute__((noinline))
static int consume_saved_global(int n) {
    int64_t noise = scrub_deep_stack(4, 77);
    int sum = (noise == 0) ? -1 : 0;
    for (int i = 0; i < n; ++i) {
        sum += g_Indirect_escaped[i];
    }
    return sum;
}

__attribute__((noinline))
static int escape_tail_indirect(int s) {
    int local_arr[4] = {10 * s, 20 * s, 30 * s, 40 * s};
    save_indirect_ptr(local_arr);
    // Notice `consume_saved_global` doesn't even take `local_arr` as an argument,
    // yet `local_arr`'s address escaped earlier via `save_indirect_ptr`!
    return consume_saved_global(4);
}

int main(void) {
    int s = g_seed;
    // sum_{i=0..7} (i+1)*(i+1) = 1 + 4 + 9 + 16 + 25 + 36 + 49 + 64 = 204
    int r1 = escape_tail_direct(s);
    if (r1 != 204) {
        printf("FAIL 08_tail_call_stack_escape_trap direct got=%d exp=204\n", r1);
        return 1;
    }

    int r2 = escape_tail_indirect(s);
    g_Indirect_escaped = NULL;
    if (r2 != 100) {
        printf("FAIL 08_tail_call_stack_escape_trap indirect got=%d exp=100\n", r2);
        return 2;
    }

    uint64_t cks = ((uint64_t)(uint32_t)r1 << 16) | (uint64_t)(uint32_t)r2;
    printf("OK 08_tail_call_stack_escape_trap checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
