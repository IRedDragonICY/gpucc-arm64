#ifndef _GPUCC_STDATOMIC_H
#define _GPUCC_STDATOMIC_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#define ATOMIC_BOOL_LOCK_FREE     __GCC_ATOMIC_BOOL_LOCK_FREE
#define ATOMIC_CHAR_LOCK_FREE     __GCC_ATOMIC_CHAR_LOCK_FREE
#define ATOMIC_CHAR16_T_LOCK_FREE __GCC_ATOMIC_CHAR16_T_LOCK_FREE
#define ATOMIC_CHAR32_T_LOCK_FREE __GCC_ATOMIC_CHAR32_T_LOCK_FREE
#define ATOMIC_WCHAR_T_LOCK_FREE  __GCC_ATOMIC_WCHAR_T_LOCK_FREE
#define ATOMIC_SHORT_LOCK_FREE    __GCC_ATOMIC_SHORT_LOCK_FREE
#define ATOMIC_INT_LOCK_FREE      __GCC_ATOMIC_INT_LOCK_FREE
#define ATOMIC_LONG_LOCK_FREE     __GCC_ATOMIC_LONG_LOCK_FREE
#define ATOMIC_LLONG_LOCK_FREE    __GCC_ATOMIC_LLONG_LOCK_FREE
#define ATOMIC_POINTER_LOCK_FREE  __GCC_ATOMIC_POINTER_LOCK_FREE

#define kill_dependency(_x) (_x)

typedef enum {
    memory_order_relaxed = 0,
    memory_order_consume = 1,
    memory_order_acquire = 2,
    memory_order_release = 3,
    memory_order_acq_rel = 4,
    memory_order_seq_cst = 5
} memory_order;

typedef _Atomic(_Bool)              atomic_bool;
typedef _Atomic(char)               atomic_char;
typedef _Atomic(signed char)        atomic_schar;
typedef _Atomic(unsigned char)      atomic_uchar;
typedef _Atomic(short)              atomic_short;
typedef _Atomic(unsigned short)     atomic_ushort;
typedef _Atomic(int)                atomic_int;
typedef _Atomic(unsigned int)       atomic_uint;
typedef _Atomic(long)               atomic_long;
typedef _Atomic(unsigned long)      atomic_ulong;
typedef _Atomic(long long)          atomic_llong;
typedef _Atomic(unsigned long long) atomic_ullong;
typedef _Atomic(size_t)             atomic_size_t;
typedef _Atomic(ptrdiff_t)          atomic_ptrdiff_t;
typedef _Atomic(intptr_t)           atomic_intptr_t;
typedef _Atomic(uintptr_t)          atomic_uintptr_t;
typedef _Atomic(int_least32_t)      atomic_int_least32_t;
typedef _Atomic(uint_least32_t)     atomic_uint_least32_t;
typedef _Atomic(int_least64_t)      atomic_int_least64_t;
typedef _Atomic(uint_least64_t)     atomic_uint_least64_t;
typedef _Atomic(int_fast32_t)       atomic_int_fast32_t;
typedef _Atomic(uint_fast32_t)      atomic_uint_fast32_t;
typedef _Atomic(int_fast64_t)       atomic_int_fast64_t;
typedef _Atomic(uint_fast64_t)      atomic_uint_fast64_t;
typedef _Atomic(intmax_t)           atomic_intmax_t;
typedef _Atomic(uintmax_t)          atomic_uintmax_t;

typedef struct { _Atomic(_Bool) __flag; } atomic_flag;
#define ATOMIC_FLAG_INIT { 0 }
#define ATOMIC_VAR_INIT(_v) (_v)
#define atomic_init(_p, _v) ((void)(*(_p) = (_v)))
#define atomic_is_lock_free(_p) __atomic_is_lock_free(sizeof(*(_p)), (_p))

#define atomic_load_explicit(_p, _m) \
    __extension__ ({ __typeof_unqual__(*(_p)) __res; __atomic_load((_p), &__res, (_m)); __res; })
#define atomic_load(_p) atomic_load_explicit((_p), memory_order_seq_cst)
#define atomic_store_explicit(_p, _v, _m) \
    __extension__ ({ __typeof_unqual__(*(_p)) __val = (_v); __atomic_store((_p), &__val, (_m)); })
#define atomic_store(_p, _v) atomic_store_explicit((_p), (_v), memory_order_seq_cst)

#define atomic_exchange_explicit(_p, _v, _m) \
    __extension__ ({ __typeof_unqual__(*(_p)) __val = (_v); __typeof_unqual__(*(_p)) __old; __atomic_exchange((_p), &__val, &__old, (_m)); __old; })
#define atomic_exchange(_p, _v) atomic_exchange_explicit((_p), (_v), memory_order_seq_cst)

#define atomic_fetch_add_explicit(_p, _a, _m) __c11_atomic_fetch_add((_p), (_a), (_m))
#define atomic_fetch_add(_p, _a) __c11_atomic_fetch_add((_p), (_a), memory_order_seq_cst)
#define atomic_fetch_sub_explicit(_p, _a, _m) __c11_atomic_fetch_sub((_p), (_a), (_m))
#define atomic_fetch_sub(_p, _a) __c11_atomic_fetch_sub((_p), (_a), memory_order_seq_cst)
#define atomic_fetch_or_explicit(_p, _a, _m)  __atomic_fetch_or((_p), (_a), (_m))
#define atomic_fetch_or(_p, _a)  __atomic_fetch_or((_p), (_a), memory_order_seq_cst)
#define atomic_fetch_and_explicit(_p, _a, _m) __atomic_fetch_and((_p), (_a), (_m))
#define atomic_fetch_and(_p, _a) __atomic_fetch_and((_p), (_a), memory_order_seq_cst)
#define atomic_fetch_xor_explicit(_p, _a, _m) __atomic_fetch_xor((_p), (_a), (_m))
#define atomic_fetch_xor(_p, _a) __atomic_fetch_xor((_p), (_a), memory_order_seq_cst)

#define atomic_compare_exchange_strong_explicit(_p, _e, _d, _ms, _mf) \
    __extension__ ({ __typeof_unqual__(*(_p)) __des = (_d); __atomic_compare_exchange((_p), (_e), &__des, 0, (_ms), (_mf)); })
#define atomic_compare_exchange_strong(_p, _e, _d) \
    atomic_compare_exchange_strong_explicit((_p), (_e), (_d), memory_order_seq_cst, memory_order_seq_cst)
#define atomic_compare_exchange_weak_explicit(_p, _e, _d, _ms, _mf) \
    __extension__ ({ __typeof_unqual__(*(_p)) __des = (_d); __atomic_compare_exchange((_p), (_e), &__des, 1, (_ms), (_mf)); })
#define atomic_compare_exchange_weak(_p, _e, _d) \
    atomic_compare_exchange_weak_explicit((_p), (_e), (_d), memory_order_seq_cst, memory_order_seq_cst)

#define atomic_thread_fence(_m) __atomic_thread_fence(_m)
#define atomic_signal_fence(_m) __atomic_signal_fence(_m)
#define atomic_flag_test_and_set_explicit(_p, _m) __atomic_test_and_set(&(_p)->__flag, (_m))
#define atomic_flag_test_and_set(_p) __atomic_test_and_set(&(_p)->__flag, memory_order_seq_cst)
#define atomic_flag_clear_explicit(_p, _m) __atomic_clear(&(_p)->__flag, (_m))
#define atomic_flag_clear(_p) __atomic_clear(&(_p)->__flag, memory_order_seq_cst)

#endif
