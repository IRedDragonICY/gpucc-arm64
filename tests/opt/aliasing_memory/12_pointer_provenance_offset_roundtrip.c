// Container-of / offsetof member-pointer back-computation & 2D subarray pointer arithmetic.
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct IntrusiveNode {
    int prev_idx;
    int next_idx;
};

struct Item {
    int64_t header;
    int32_t id;
    struct IntrusiveNode link;
    int64_t value;
};

__attribute__((noinline))
static int64_t mutate_via_member_ptr(struct IntrusiveNode *np, int64_t delta) {
    char *raw = (char *)np - offsetof(struct Item, link);
    struct Item *it = (struct Item *)raw;
    it->value += delta + (int64_t)it->id;
    it->header ^= it->value;
    return it->value;
}

__attribute__((noinline))
static int64_t matrix_diag_walk(int32_t (*mat)[6], int rows) {
    int64_t acc = 0;
    for (int r = 0; r < rows; ++r) {
        int32_t *row_end = &mat[r][0] + 6; // legal one-past-end
        int32_t *p = row_end - (r + 1);
        *p += (r + 1) * 10;
        acc += (int64_t)mat[r][5 - r] * (int64_t)(r + 1);
    }
    return acc;
}

int main(void) {
    int s = g_seed;
    struct Item items[4];
    for (int i = 0; i < 4; ++i) {
        items[i].header = 0x100 + i;
        items[i].id = (i + 1) * s;
        items[i].link.prev_idx = i - 1;
        items[i].link.next_idx = i + 1;
        items[i].value = (int64_t)(i * 100);
    }

    uint64_t cks = 0;
    for (int r = 0; r < 8; ++r) {
        int idx = (r * 3) & 3;
        int64_t v = mutate_via_member_ptr(&items[idx].link, (int64_t)(r * 7 + 5));
        cks = cks * 131ULL + (uint64_t)v + (uint64_t)items[idx].header;
    }

    if (items[0].value == 0 || items[3].value == 300) {
        printf("FAIL 12_pointer_provenance_offset_roundtrip container mutation lost\n");
        return 1;
    }

    int32_t mat[6][6];
    for (int r = 0; r < 6; ++r) {
        for (int c = 0; c < 6; ++c) {
            mat[r][c] = r * 6 + c + s;
        }
    }
    int64_t diag = matrix_diag_walk(mat, 6);
    // For r=0..5, mat[r][5-r] was r*6+(5-r)+1 = 5*r+6, plus (r+1)*10 = 15*r+16
    int64_t exp_diag = 0;
    for (int r = 0; r < 6; ++r) exp_diag += (int64_t)(15 * r + 16) * (int64_t)(r + 1);
    if (diag != exp_diag) {
        printf("FAIL 12_pointer_provenance_offset_roundtrip diag=%lld exp=%lld\n",
               (long long)diag, (long long)exp_diag);
        return 2;
    }

    cks ^= (uint64_t)diag;
    printf("OK 12_pointer_provenance_offset_roundtrip checksum=0x%016llx\n",
           (unsigned long long)cks);
    return 0;
}
