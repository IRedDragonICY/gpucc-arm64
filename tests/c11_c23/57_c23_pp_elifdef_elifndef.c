// FLAGS: -std=c23
// C23 preprocessor #elifdef and #elifndef (including defined-to-0 and nested chains).

#define DEF_ZERO 0
#define DEF_ONE 1

// Chain 1: #ifdef false -> #elifdef true (even when macro expands to 0!)
#ifdef NOT_DEFINED_A
static int c1 = 1;
#elifdef DEF_ZERO
static int c1 = 2;
#else
static int c1 = 3;
#endif

// Chain 2: #ifdef false -> #elifndef true
#ifdef NOT_DEFINED_A
static int c2 = 1;
#elifndef NOT_DEFINED_B
static int c2 = 20;
#else
static int c2 = 30;
#endif

// Chain 3: #if 0 -> #elifdef skipped -> #elifndef skipped -> #elifdef taken
#if 0
static int c3 = 1;
#elifdef NOT_DEFINED_A
static int c3 = 2;
#elifndef DEF_ONE
static int c3 = 3;
#elifdef DEF_ONE
static int c3 = 40;
#else
static int c3 = 50;
#endif

// Chain 4: first branch taken skips subsequent #elifdef/#elifndef
#ifdef DEF_ONE
#  ifdef NOT_DEFINED_A
static int c4 = 1;
#  elifndef NOT_DEFINED_B
static int c4 = 5;
#  endif
#elifdef DEF_ZERO
static int c4 = 99;
#endif

int main(void) {
    if (c1 != 2) return 1;
    if (c2 != 20) return 2;
    if (c3 != 40) return 3;
    if (c4 != 5) return 4;
    return 0;
}
