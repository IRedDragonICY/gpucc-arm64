// `volatile` store & load preservation:
// Writing `v = 1; v = 2; v = 3;` and reading `int a = v; int b = v;` MUST NOT be collapsed by DSE/CSE,
// and `volatile` locals must never be promoted to non-memory registers across indirect accesses.
#include <signal.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;
static volatile sig_atomic_t g_sig_ticks = 0;
static volatile int *g_watch_vp = NULL;

static void on_usr1(int sig) {
    (void)sig;
    g_sig_ticks = g_sig_ticks + 1;
}

__attribute__((noinline))
static void bind_volatile_ptr(volatile int *vp) {
    g_watch_vp = vp;
}

__attribute__((noinline))
static int inspect_and_mutate_watched(int addend) {
    int cur = *g_watch_vp;
    *g_watch_vp = cur + addend;
    return cur;
}

__attribute__((noinline))
static int volatile_sequence_func(int init) {
    volatile int v = init;
    bind_volatile_ptr(&v);

    // Three sequential volatile writes followed by helper observation
    v = 10;
    v = 20;
    v = 30;
    int seen1 = inspect_and_mutate_watched(7); // sees 30, sets v = 37

    // Consecutive volatile reads (must reload from stack memory!)
    int r1 = v;
    int seen2 = inspect_and_mutate_watched(5); // sees 37, sets v = 42
    int r2 = v;

    // Self-subtract `v - v` on volatile MUST emit two reads (and evaluate cleanly to 0 here)
    int self_diff = v - v;
    g_watch_vp = NULL;
    return seen1 * 1000 + r1 * 100 + seen2 * 10 + r2 + self_diff;
}

__attribute__((noinline))
static int volatile_signal_cse_check(void) {
    int before = (int)g_sig_ticks;
    raise(SIGUSR1);
    int after = (int)g_sig_ticks;
    return after - before;
}

int main(void) {
    signal(SIGUSR1, on_usr1);

    int res = volatile_sequence_func(1 * g_seed);
    // seen1=30 -> 30000, r1=37 -> 3700, seen2=37 -> 370, r2=42 -> 34112
    if (res != 34112) {
        printf("FAIL 01_volatile_store_load_sequence res=%d exp=34112\n", res);
        return 1;
    }

    int dsig = volatile_signal_cse_check();
    if (dsig != 1) {
        printf("FAIL 01_volatile_store_load_sequence dsig=%d\n", dsig);
        return 2;
    }

    uint64_t cks = (uint64_t)(uint32_t)res ^ ((uint64_t)(uint32_t)dsig << 24);
    printf("OK 01_volatile_store_load_sequence checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
