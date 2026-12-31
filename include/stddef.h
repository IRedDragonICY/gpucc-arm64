#ifndef _GPUCC_STDDEF_H
#define _GPUCC_STDDEF_H

typedef unsigned long size_t;
typedef long ptrdiff_t;
#ifndef __wchar_t_defined
#define __wchar_t_defined 1
typedef int wchar_t;
#endif
typedef struct {
    long long __ll __attribute__((__aligned__(__alignof__(long long))));
    long double __ld __attribute__((__aligned__(__alignof__(long double))));
} max_align_t;

#ifndef NULL
#define NULL ((void *)0)
#endif

#define offsetof(type, member) __builtin_offsetof(type, member)

#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 202311L
typedef __typeof__(nullptr) nullptr_t;
#define unreachable() (__builtin_unreachable())
#endif

#endif
