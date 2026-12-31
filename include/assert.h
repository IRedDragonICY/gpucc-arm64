#include_next <assert.h>

#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 202311L
#undef static_assert
#elif defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L
#ifndef static_assert
#define static_assert _Static_assert
#endif
#endif
