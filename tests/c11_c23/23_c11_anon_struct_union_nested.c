// FLAGS: -std=c11
// 3-level nested anonymous structs and unions, offsetof, and bitfields inside anonymous structs.

#include <stddef.h>

struct DeepMsg {
    int header;
    union {
        struct {
            short tag;
            union {
                struct {
                    int leaf_a;
                    int leaf_b;
                };
                long long combined;
            };
        };
        struct {
            unsigned int flags_lo : 4;
            unsigned int flags_hi : 4;
            unsigned int reserved : 24;
        };
    };
    int footer;
};

_Static_assert(offsetof(struct DeepMsg, leaf_b) == offsetof(struct DeepMsg, leaf_a) + sizeof(int),
               "leaf_b follows leaf_a");
_Static_assert(offsetof(struct DeepMsg, leaf_a) == offsetof(struct DeepMsg, combined),
               "leaf_a aliases combined");

int main(void) {
    struct DeepMsg m = { 0 };
    m.header = 1;
    m.tag = 5;
    m.leaf_a = 100;
    m.leaf_b = 200;
    m.footer = 9;

    int *pa = &m.leaf_a;
    int *pb = &m.leaf_b;
    if (*pa != 100 || *pb != 200) return 1;
    *pb = 250;
    if (m.leaf_b != 250) return 2;

    struct DeepMsg m2 = { 0 };
    m2.flags_lo = 0xA;
    m2.flags_hi = 0x5;
    if (m2.flags_lo != 0xA || m2.flags_hi != 0x5) return 3;
    return (m.header + m.tag + m.leaf_a + m.leaf_b + m.footer == 365) ? 0 : 4;
}
