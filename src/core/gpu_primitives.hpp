#pragma once
#include "core/dev_utils.cuh"
#include <cstddef>
#include <cstdint>

// Typed host wrappers around CUB DeviceScan / DeviceRadixSort / DeviceReduce.
// Keeps <cub/cub.cuh> isolated in a single .cu TU so neither host .cpp drivers
// nor other .cu kernel TUs pay CUB template instantiation cost.
namespace gpu_prim {

// 2-step CUB-compatible query/run overloads (d_tmp == nullptr queries tmp_bytes)
void exclusive_sum_u32(void* d_tmp, size_t& tmp_bytes, const uint32_t* d_in, uint32_t* d_out, uint32_t n);
void exclusive_sum_i32(void* d_tmp, size_t& tmp_bytes, const int32_t* d_in, int32_t* d_out, uint32_t n);
void dfa_exclusive_scan(void* d_tmp, size_t& tmp_bytes, const uint64_t* d_in, uint64_t* d_out, uint32_t n);

void sort_keys_u32(void* d_tmp, size_t& tmp_bytes, const uint32_t* d_in, uint32_t* d_out, uint32_t n);
void sort_pairs_u32(void* d_tmp, size_t& tmp_bytes,
                    const uint32_t* d_kin, uint32_t* d_kout,
                    const uint32_t* d_vin, uint32_t* d_vout,
                    uint32_t n, int end_bit = 32);
void sort_pairs_u64(void* d_tmp, size_t& tmp_bytes,
                    const uint64_t* d_kin, uint64_t* d_kout,
                    const uint32_t* d_vin, uint32_t* d_vout,
                    uint32_t n);
void sort_pairs_desc_u32(void* d_tmp, size_t& tmp_bytes,
                         const uint32_t* d_kin, uint32_t* d_kout,
                         const uint32_t* d_vin, uint32_t* d_vout,
                         uint32_t n);
void reduce_sum_u32(void* d_tmp, size_t& tmp_bytes, const uint32_t* d_in, uint32_t* d_out, uint32_t n);

// Convenience 1-call wrappers using a reusable DevBuf
inline void exclusive_sum(DevBuf& tmp, const uint32_t* d_in, uint32_t* d_out, uint32_t n) {
    size_t tb = 0;
    exclusive_sum_u32(nullptr, tb, d_in, d_out, n);
    void* p = tmp.ensure<uint8_t>(tb + 16u);
    exclusive_sum_u32(p, tb, d_in, d_out, n);
}

inline void exclusive_sum(DevBuf& tmp, const int32_t* d_in, int32_t* d_out, uint32_t n) {
    size_t tb = 0;
    exclusive_sum_i32(nullptr, tb, d_in, d_out, n);
    void* p = tmp.ensure<uint8_t>(tb + 16u);
    exclusive_sum_i32(p, tb, d_in, d_out, n);
}

inline void sort_pairs_desc(DevBuf& tmp,
                            const uint32_t* d_kin, uint32_t* d_kout,
                            const uint32_t* d_vin, uint32_t* d_vout,
                            uint32_t n) {
    size_t tb = 0;
    sort_pairs_desc_u32(nullptr, tb, d_kin, d_kout, d_vin, d_vout, n);
    void* p = tmp.ensure<uint8_t>(tb + 16u);
    sort_pairs_desc_u32(p, tb, d_kin, d_kout, d_vin, d_vout, n);
}

inline void reduce_sum(DevBuf& tmp, const uint32_t* d_in, uint32_t* d_out, uint32_t n) {
    size_t tb = 0;
    reduce_sum_u32(nullptr, tb, d_in, d_out, n);
    void* p = tmp.ensure<uint8_t>(tb + 16u);
    reduce_sum_u32(p, tb, d_in, d_out, n);
}

} // namespace gpu_prim
