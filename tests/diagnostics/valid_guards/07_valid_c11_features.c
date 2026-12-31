// FLAGS: -std=c11 -pedantic-errors
// Positive guard: valid ISO C11 features under strict -std=c11 -pedantic-errors.

#include <stdalign.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdnoreturn.h>
#include <uchar.h>

_Static_assert(sizeof(int) >= 4, "C11 static assert");

struct AnonC11 {
    int kind;
    union {
        struct {
            int x;
            int y;
        };
        double d;
    };
};

_Alignas(16) int g_aligned_c11 = 7;
_Thread_local int g_tls_c11 = 42;
static _Atomic(int) g_atom_c11 = 0;

noreturn void c11_abort_decl(void);

int valid_c11_guard(int v) {
    struct AnonC11 s = { .kind = 1, .x = v, .y = v + 1 };
    int tag = _Generic(s.x, int: 1, double: 2, default: 0);
    const char *u8s = u8"ok";
    const char16_t *u16s = u"ok";
    const char32_t *u32s = U"ok";
    atomic_fetch_add(&g_atom_c11, 1);
    return tag + s.x + s.y + g_aligned_c11 + g_tls_c11
         + (int)u8s[0] + (int)u16s[0] + (int)u32s[0]
         + (int)_Alignof(max_align_t) + (int)alignof(double);
}
