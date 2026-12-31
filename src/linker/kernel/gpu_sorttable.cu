#include "linker/kernel/gpu_sorttable.hpp"
#include "linker/kernel/gpu_klink_pool.hpp"
#include "core/gpu_primitives.hpp"
#include <cuda_runtime.h>

namespace gpucc::klink {

namespace {

__device__ __forceinline__ int32_t ld_i32_le(const uint8_t* p) {
    uint32_t v = (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
                 ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
    return (int32_t)v;
}

__device__ __forceinline__ void st_i32_le(uint8_t* p, int32_t sv) {
    uint32_t v = (uint32_t)sv;
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

struct ExSaved {
    int32_t norm_insn;
    int32_t norm_fixup;
    int32_t data;
};

__global__ void k_extable_prep(
    const uint8_t* __restrict__ extab,
    ExSaved* __restrict__ saved,
    uint32_t* __restrict__ keys,
    uint32_t* __restrict__ vals,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    uint32_t boff = i * 12u;
    int32_t insn  = ld_i32_le(extab + boff + 0u) + (int32_t)boff;
    int32_t fixup = ld_i32_le(extab + boff + 4u) + (int32_t)(boff + 4u);
    int32_t data  = ld_i32_le(extab + boff + 8u);
    saved[i] = {insn, fixup, data};
    keys[i] = (uint32_t)insn ^ 0x80000000u;
    vals[i] = i;
}

__global__ void k_extable_scatter(
    uint8_t* __restrict__ extab,
    const ExSaved* __restrict__ saved,
    const uint32_t* __restrict__ sorted_vals,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    ExSaved e = saved[sorted_vals[i]];
    uint32_t boff = i * 12u;
    st_i32_le(extab + boff + 0u, e.norm_insn - (int32_t)boff);
    st_i32_le(extab + boff + 4u, e.norm_fixup - (int32_t)(boff + 4u));
    st_i32_le(extab + boff + 8u, e.data);
}

__global__ void k_clear_u32(uint8_t* ptr) {
    if (threadIdx.x == 0 && blockIdx.x == 0) {
        ptr[0] = 0; ptr[1] = 0; ptr[2] = 0; ptr[3] = 0;
    }
}

struct OrcSaved {
    uint8_t b[6];
};

__global__ void k_orc_prep(
    const uint8_t* __restrict__ orc_ip,
    const uint8_t* __restrict__ orc_unwind,
    uint64_t orc_ip_vaddr,
    uint64_t* __restrict__ saved_abs_ip,
    OrcSaved* __restrict__ saved_orc,
    uint32_t* __restrict__ is_defined_key,
    uint32_t* __restrict__ idx0,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    int32_t rel = ld_i32_le(orc_ip + i * 4u);
    uint64_t abs_ip = orc_ip_vaddr + (uint64_t)i * 4ull + (uint64_t)(int64_t)rel;
    saved_abs_ip[i] = abs_ip;
    OrcSaved s;
    const uint8_t* src = orc_unwind + i * 6u;
    for (int k = 0; k < 6; ++k) s.b[k] = src[k];
    saved_orc[i] = s;
    uint32_t orc_type = (uint32_t)(s.b[5] & 0x7u);
    is_defined_key[i] = (orc_type == 0u) ? 0u : 1u;
    idx0[i] = i;
}

__global__ void k_orc_gather_ip(
    const uint64_t* __restrict__ saved_abs_ip,
    const uint32_t* __restrict__ idx_in,
    uint64_t* __restrict__ ip_keys,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    ip_keys[i] = saved_abs_ip[idx_in[i]];
}

__global__ void k_orc_scatter(
    uint8_t* __restrict__ orc_ip,
    uint8_t* __restrict__ orc_unwind,
    uint64_t orc_ip_vaddr,
    const uint64_t* __restrict__ saved_abs_ip,
    const OrcSaved* __restrict__ saved_orc,
    const uint32_t* __restrict__ sorted_idx,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    uint32_t old_i = sorted_idx[i];
    int64_t new_rel = (int64_t)saved_abs_ip[old_i] - (int64_t)(orc_ip_vaddr + (uint64_t)i * 4ull);
    st_i32_le(orc_ip + i * 4u, (int32_t)new_rel);
    OrcSaved s = saved_orc[old_i];
    uint8_t* dst = orc_unwind + i * 6u;
    for (int k = 0; k < 6; ++k) dst[k] = s.b[k];
}

} // namespace

bool gpu_run_sorttable(uint8_t* d_out_img, const SorttableParams& p, std::string& err) {
    auto& pool = KernelLinkPool::instance();
    const uint32_t blk = 256;

    // 1. Sort __ex_table (12-byte entries)
    if (p.has_extable && p.extable_size >= 12u) {
        if (p.extable_size % 12u != 0) {
            err = "gpu_run_sorttable: __ex_table size not a multiple of 12";
            return false;
        }
        uint32_t n = (uint32_t)(p.extable_size / 12u);
        uint32_t grd = (n + blk - 1u) / blk;
        size_t tb = 0;
        gpu_prim::sort_pairs_u32(nullptr, tb, nullptr, nullptr, nullptr, nullptr, n, 32);
        pool.st_arena.reset((size_t)n * (sizeof(ExSaved) + 4 * sizeof(uint32_t)) + tb + 4096);

        ExSaved* d_saved = pool.st_arena.alloc<ExSaved>(n);
        uint32_t* d_kin = pool.st_arena.alloc<uint32_t>(n);
        uint32_t* d_kout = pool.st_arena.alloc<uint32_t>(n);
        uint32_t* d_vin = pool.st_arena.alloc<uint32_t>(n);
        uint32_t* d_vout = pool.st_arena.alloc<uint32_t>(n);
        uint8_t* d_tmp = pool.st_arena.alloc<uint8_t>(tb + 64);

        uint8_t* d_extab = d_out_img + p.extable_file_off;
        k_extable_prep<<<grd, blk>>>(d_extab, d_saved, d_kin, d_vin, n);
        gpu_prim::sort_pairs_u32(d_tmp, tb, d_kin, d_kout, d_vin, d_vout, n, 32);
        k_extable_scatter<<<grd, blk>>>(d_extab, d_saved, d_vout, n);
    }

    if (p.has_sort_needed_flag) {
        k_clear_u32<<<1, 1>>>(d_out_img + p.sort_needed_file_off);
    }

    // 2. Sort .orc_unwind_ip + .orc_unwind together
    if (p.has_orc && p.orc_ip_size >= 4u) {
        if ((p.orc_ip_size % 4u) != 0 || (p.orc_unwind_size % 6u) != 0 ||
            (p.orc_ip_size / 4u) != (p.orc_unwind_size / 6u)) {
            err = "gpu_run_sorttable: inconsistent ORC unwind table sizes";
            return false;
        }
        uint32_t n = (uint32_t)(p.orc_ip_size / 4u);
        uint32_t grd = (n + blk - 1u) / blk;

        size_t tb1 = 0, tb2 = 0;
        gpu_prim::sort_pairs_u32(nullptr, tb1, nullptr, nullptr, nullptr, nullptr, n, 1);
        gpu_prim::sort_pairs_u64(nullptr, tb2, nullptr, nullptr, nullptr, nullptr, n);
        size_t tb_max = tb1 > tb2 ? tb1 : tb2;
        pool.st_arena.reset((size_t)n * (3 * sizeof(uint64_t) + sizeof(OrcSaved) + 5 * sizeof(uint32_t)) + tb_max + 4096);

        uint64_t* d_abs = pool.st_arena.alloc<uint64_t>(n);
        OrcSaved* d_orc = pool.st_arena.alloc<OrcSaved>(n);
        uint32_t* def_in = pool.st_arena.alloc<uint32_t>(n);
        uint32_t* def_out = pool.st_arena.alloc<uint32_t>(n);
        uint32_t* idx0 = pool.st_arena.alloc<uint32_t>(n);
        uint32_t* idx1 = pool.st_arena.alloc<uint32_t>(n);
        uint32_t* idx2 = pool.st_arena.alloc<uint32_t>(n);
        uint64_t* ip_in = pool.st_arena.alloc<uint64_t>(n);
        uint64_t* ip_out = pool.st_arena.alloc<uint64_t>(n);
        uint8_t* d_tmp = pool.st_arena.alloc<uint8_t>(tb_max + 64);

        uint8_t* d_oip = d_out_img + p.orc_ip_file_off;
        uint8_t* d_oun = d_out_img + p.orc_unwind_file_off;

        k_orc_prep<<<grd, blk>>>(d_oip, d_oun, p.orc_ip_vaddr, d_abs, d_orc, def_in, idx0, n);
        gpu_prim::sort_pairs_u32(d_tmp, tb1, def_in, def_out, idx0, idx1, n, 1);
        k_orc_gather_ip<<<grd, blk>>>(d_abs, idx1, ip_in, n);
        gpu_prim::sort_pairs_u64(d_tmp, tb2, ip_in, ip_out, idx1, idx2, n);
        k_orc_scatter<<<grd, blk>>>(d_oip, d_oun, p.orc_ip_vaddr, d_abs, d_orc, idx2, n);
    }

    cudaError_t ce = cudaGetLastError();
    if (ce != cudaSuccess) {
        err = std::string("CUDA error in gpu_run_sorttable: ") + cudaGetErrorString(ce);
        return false;
    }
    return true;
}

} // namespace gpucc::klink
