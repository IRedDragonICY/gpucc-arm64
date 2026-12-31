#ifndef _GPUCC_STDCKDINT_H
#define _GPUCC_STDCKDINT_H

#define ckd_add(_dst, _lhs, _rhs) ((_Bool)__builtin_add_overflow((_lhs), (_rhs), (_dst)))
#define ckd_sub(_dst, _lhs, _rhs) ((_Bool)__builtin_sub_overflow((_lhs), (_rhs), (_dst)))
#define ckd_mul(_dst, _lhs, _rhs) ((_Bool)__builtin_mul_overflow((_lhs), (_rhs), (_dst)))

#endif
