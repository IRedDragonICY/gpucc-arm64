// Double-indirection pointer swaps (int **pp, struct Node **head) inside loops.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct Node {
    int val;
    struct Node *next;
};

__attribute__((noinline))
static void swap_ptrs_and_bump(int **pa, int **pb, int delta) {
    **pa += delta;
    int *tmp = *pa;
    *pa = *pb;
    *pb = tmp;
    **pa -= 1;
}

__attribute__((noinline))
static struct Node *reverse_and_scale(struct Node *head, int scale) {
    struct Node *prev = NULL;
    struct Node *cur = head;
    while (cur != NULL) {
        struct Node *nxt = cur->next;
        cur->val *= scale;
        cur->next = prev;
        prev = cur;
        cur = nxt;
    }
    return prev;
}

int main(void) {
    int s = g_seed;
    int x = 10 * s;
    int y = 50 * s;
    int *px = &x;
    int *py = &y;

    for (int i = 1; i <= 7; ++i) {
        swap_ptrs_and_bump(&px, &py, i * 3);
    }
    // After 7 swaps (odd), px points to y and py points to x
    if (px != &y || py != &x) {
        printf("FAIL 14_double_indirection_ptr_swap pointer target mismatch\n");
        return 1;
    }

    struct Node nodes[6];
    for (int i = 0; i < 6; ++i) {
        nodes[i].val = (i + 1) * s;
        nodes[i].next = (i + 1 < 6) ? &nodes[i + 1] : NULL;
    }
    struct Node *rev = reverse_and_scale(&nodes[0], 3);
    int expected_val = 18;
    uint64_t cks = (uint64_t)(uint32_t)x ^ ((uint64_t)(uint32_t)y << 16);
    for (struct Node *p = rev; p != NULL; p = p->next) {
        if (p->val != expected_val) {
            printf("FAIL 14_double_indirection_ptr_swap node got=%d exp=%d\n", p->val, expected_val);
            return 2;
        }
        cks = cks * 131ULL + (uint64_t)(uint32_t)p->val;
        expected_val -= 3;
    }

    printf("OK 14_double_indirection_ptr_swap checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
