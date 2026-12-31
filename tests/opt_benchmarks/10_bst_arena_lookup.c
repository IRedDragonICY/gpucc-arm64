#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define NUM_NODES 16384
#define BASE_LOOKUPS 240000

static volatile uint64_t g_seed = 0xC2B2AE3D27D4EB4FULL;
static volatile uint64_t g_sink = 0;

typedef struct BstNode {
    uint64_t key;
    uint64_t val;
    struct BstNode *left;
    struct BstNode *right;
} BstNode;

static inline uint64_t next_rng(uint64_t *s) {
    uint64_t x = *s;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    *s = x;
    return x * 0x2545F4914F6CDD1DULL;
}

__attribute__((noinline))
static BstNode *bst_build_arena(BstNode *arena, int count, uint64_t seed, uint64_t *keys_out) {
    uint64_t rng = seed;
    int used = 0;
    BstNode *root = NULL;

    for (int i = 0; i < count; i++) {
        uint64_t k = next_rng(&rng) & 0x0000FFFFFFFFFFFFULL;
        keys_out[i] = k;

        if (!root) {
            BstNode *n = &arena[used++];
            n->key = k;
            n->val = (uint64_t)(i + 1) * 0x9E37ULL;
            n->left = NULL;
            n->right = NULL;
            root = n;
            continue;
        }

        BstNode *cur = root;
        for (;;) {
            if (k < cur->key) {
                if (!cur->left) {
                    BstNode *n = &arena[used++];
                    n->key = k;
                    n->val = (uint64_t)(i + 1) * 0x9E37ULL;
                    n->left = NULL;
                    n->right = NULL;
                    cur->left = n;
                    break;
                }
                cur = cur->left;
            } else if (k > cur->key) {
                if (!cur->right) {
                    BstNode *n = &arena[used++];
                    n->key = k;
                    n->val = (uint64_t)(i + 1) * 0x9E37ULL;
                    n->left = NULL;
                    n->right = NULL;
                    cur->right = n;
                    break;
                }
                cur = cur->right;
            } else {
                cur->val += (uint64_t)(i + 1);
                break;
            }
        }
    }
    return root;
}

__attribute__((noinline))
static uint64_t bst_lookup_batch(const BstNode *root, const uint64_t *keys, int num_keys,
                                 int lookups, uint64_t query_seed) {
    uint64_t rng = query_seed;
    uint64_t acc = 0;
    uint32_t mask = (uint32_t)(num_keys - 1);

    for (int i = 0; i < lookups; i++) {
        uint64_t r = next_rng(&rng);
        uint64_t target;
        if ((i & 3) != 0) {
            target = keys[(uint32_t)r & mask];
        } else {
            target = r & 0x0000FFFFFFFFFFFFULL;
        }

        const BstNode *cur = root;
        uint64_t steps = 0;
        while (cur != NULL) {
            steps++;
            if (target == cur->key) {
                acc += cur->val ^ (steps * 0x517CC1B7ULL);
                break;
            }
            cur = (target < cur->key) ? cur->left : cur->right;
        }
        acc ^= steps;
    }
    return acc;
}

static void bst_inorder_acc(const BstNode *node, uint64_t *rank, uint64_t *acc, uint64_t *prev_key) {
    while (node != NULL) {
        bst_inorder_acc(node->left, rank, acc, prev_key);
        if (*rank > 0 && node->key <= *prev_key) {
            *acc = 0xDEAD0000DEAD0010ULL;
            return;
        }
        *prev_key = node->key;
        (*rank)++;
        *acc ^= (node->key + node->val) * (*rank);
        node = node->right;
    }
}

__attribute__((noinline))
static uint64_t run_bench(int lookups, uint64_t seed) {
    BstNode *arena = (BstNode *)malloc((size_t)NUM_NODES * sizeof(BstNode));
    uint64_t *keys = (uint64_t *)malloc((size_t)NUM_NODES * sizeof(uint64_t));
    if (!arena || !keys) {
        free(arena);
        free(keys);
        return 0;
    }

    BstNode *root = bst_build_arena(arena, NUM_NODES, seed, keys);
    uint64_t hit_acc = bst_lookup_batch(root, keys, NUM_NODES, lookups, seed ^ 0xA5A5A5A55A5A5A5AULL);

    uint64_t rank = 0;
    uint64_t order_acc = 0x14057B7EF767814FULL;
    uint64_t prev_key = 0;
    bst_inorder_acc(root, &rank, &order_acc, &prev_key);

    free(arena);
    free(keys);
    return hit_acc ^ order_acc ^ (rank << 32);
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int lookups = BASE_LOOKUPS / div;
    if (lookups < 1000) lookups = 1000;

    uint64_t csum = run_bench(lookups, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x0170DD56CDF9E4F4ULL;
    const uint64_t expected_quick = 0x017E904730B80694ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL bst_arena_lookup: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL bst_arena_lookup(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH bst_arena_lookup checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
