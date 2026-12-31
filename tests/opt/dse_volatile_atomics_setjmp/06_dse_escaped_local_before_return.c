// DSE end-of-function local lifetime trap:
// Stores to an escaped local array/struct BEFORE a callee call that reads the escaped pointer
// MUST NOT be treated as dead stores just because the local is never read directly afterwards!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;
static int32_t *g_reader_view = NULL;

__attribute__((noinline))
static void publish_view(int32_t *p) {
    g_reader_view = p;
}

__attribute__((noinline))
static int64_t consume_published_view(int n) {
    int64_t sum = 0;
    for (int i = 0; i < n; ++i) {
        sum += (int64_t)g_reader_view[i] * (int64_t)(i + 1);
    }
    return sum;
}

__attribute__((noinline))
static int64_t dse_escaped_before_call(int seed) {
    int32_t local_buf[8];
    publish_view(local_buf);

    // local_buf is written AFTER publish_view, then never named again in this function!
    // Unsound DSE that deletes stores to locals not syntactically read before `return` will break this!
    for (int i = 0; i < 8; ++i) {
        local_buf[i] = (i * 13 + 7) * seed;
    }

    int64_t res = consume_published_view(8);
    g_reader_view = NULL;
    return res;
}

int main(void) {
    int s = g_seed;
    int64_t got = dse_escaped_before_call(s);

    int64_t exp = 0;
    for (int i = 0; i < 8; ++i) {
        exp += (int64_t)(i * 13 + 7) * (int64_t)(i + 1);
    }
    if (got != exp) {
        printf("FAIL 06_dse_escaped_local_before_return got=%lld exp=%lld\n",
               (long long)got, (long long)exp);
        return 1;
    }

    printf("OK 06_dse_escaped_local_before_return checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
