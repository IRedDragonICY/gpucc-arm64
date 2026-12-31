#include "core/gpu_primitives.hpp"
#include <cub/device/device_radix_sort.cuh>
#include <cub/device/device_reduce.cuh>
#include <cub/device/device_scan.cuh>

namespace gpu_prim {

void exclusive_sum_u32(void* d_tmp, size_t& tmp_bytes, const uint32_t* d_in, uint32_t* d_out, uint32_t n) {
    CUDA_CHECK(cub::DeviceScan::ExclusiveSum(d_tmp, tmp_bytes, d_in, d_out, n));
}

void exclusive_sum_i32(void* d_tmp, size_t& tmp_bytes, const int32_t* d_in, int32_t* d_out, uint32_t n) {
    CUDA_CHECK(cub::DeviceScan::ExclusiveSum(d_tmp, tmp_bytes, d_in, d_out, n));
}

void dfa_exclusive_scan(void* d_tmp, size_t& tmp_bytes, const uint64_t* d_in, uint64_t* d_out, uint32_t n) {
    DfaComposeOp compose_op;
    CUDA_CHECK(cub::DeviceScan::ExclusiveScan(d_tmp, tmp_bytes, d_in, d_out, compose_op, DFA_IDENTITY, n));
}

void sort_keys_u32(void* d_tmp, size_t& tmp_bytes, const uint32_t* d_in, uint32_t* d_out, uint32_t n) {
    CUDA_CHECK(cub::DeviceRadixSort::SortKeys(d_tmp, tmp_bytes, d_in, d_out, n));
}

void sort_pairs_u32(void* d_tmp, size_t& tmp_bytes,
                    const uint32_t* d_kin, uint32_t* d_kout,
                    const uint32_t* d_vin, uint32_t* d_vout,
                    uint32_t n, int end_bit) {
    CUDA_CHECK(cub::DeviceRadixSort::SortPairs(d_tmp, tmp_bytes, d_kin, d_kout, d_vin, d_vout, n, 0, end_bit));
}

void sort_pairs_u64(void* d_tmp, size_t& tmp_bytes,
                    const uint64_t* d_kin, uint64_t* d_kout,
                    const uint32_t* d_vin, uint32_t* d_vout,
                    uint32_t n) {
    CUDA_CHECK(cub::DeviceRadixSort::SortPairs(d_tmp, tmp_bytes, d_kin, d_kout, d_vin, d_vout, n));
}

void sort_pairs_desc_u32(void* d_tmp, size_t& tmp_bytes,
                         const uint32_t* d_kin, uint32_t* d_kout,
                         const uint32_t* d_vin, uint32_t* d_vout,
                         uint32_t n) {
    CUDA_CHECK(cub::DeviceRadixSort::SortPairsDescending(d_tmp, tmp_bytes, d_kin, d_kout, d_vin, d_vout, n));
}

void reduce_sum_u32(void* d_tmp, size_t& tmp_bytes, const uint32_t* d_in, uint32_t* d_out, uint32_t n) {
    CUDA_CHECK(cub::DeviceReduce::Sum(d_tmp, tmp_bytes, d_in, d_out, n));
}

} // namespace gpu_prim
