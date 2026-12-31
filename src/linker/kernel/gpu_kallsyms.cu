#include "linker/kernel/gpu_kallsyms.hpp"
#include "linker/kernel/gpu_klink_pool.hpp"
#include "core/gpu_primitives.hpp"
#include <cuda_runtime.h>
#include <cstring>

namespace gpucc::klink {

static inline uint32_t align8_u32(uint32_t v) { return (v + 7u) & ~7u; }

KallsymsLayout compute_kallsyms_layout(uint32_t num_syms, uint32_t total_encoded_name_bytes) {
    KallsymsLayout L;
    L.reserved_num_syms = num_syms;
    L.reserved_names_bytes = total_encoded_name_bytes;

    uint32_t off = 0;
    L.off_num_syms = off;
    off = align8_u32(off + 4u);

    L.off_names = off;
    off = align8_u32(off + (total_encoded_name_bytes ? total_encoded_name_bytes : 8u));

    uint32_t markers_cnt = (num_syms + 255u) / 256u;
    if (markers_cnt == 0) markers_cnt = 1;
    L.off_markers = off;
    off = align8_u32(off + markers_cnt * 4u);

    L.off_token_table = off;
    off = align8_u32(off + 511u); // [0]=0, [1..255] = {c, 0}

    L.off_token_index = off;
    off = align8_u32(off + 256u * 2u);

    L.off_offsets = off;
    off = align8_u32(off + (num_syms ? num_syms * 4u : 4u));

    L.off_relative_base = off;
    off = align8_u32(off + 8u);

    L.off_seqs_of_names = off;
    off = align8_u32(off + (num_syms ? num_syms * 3u : 4u));

    L.total_size = off;
    return L;
}

static inline bool starts_with(const char* s, size_t len, const char* pfx, size_t pl) {
    return len >= pl && std::memcmp(s, pfx, pl) == 0;
}

static inline bool ends_with(const char* s, size_t len, const char* sfx, size_t sl) {
    return len >= sl && std::memcmp(s + len - sl, sfx, sl) == 0;
}

bool kallsyms_is_ignored_name(const char* name, size_t len) {
    if (len == 0 || len >= 512) return true;
    char c0 = name[0];
    if (c0 == '$') return true;
    if (c0 == '.' && len >= 2 && name[1] == 'L') return true;
    if (c0 == '_' && len >= 2 && name[1] == '_') {
        if (starts_with(name, len, "__crc_", 6)) return true;
        if (starts_with(name, len, "__kstrtab_", 10)) return true;
        if (starts_with(name, len, "__kstrtabns_", 12)) return true;
        if (starts_with(name, len, "__kcfi_typeid_", 14)) return true;
        if (starts_with(name, len, "__efistub_", 10)) return true;
        if (starts_with(name, len, "__pi_$", 6)) return true;
        if (starts_with(name, len, "__pi_.L", 7)) return true;
        if (starts_with(name, len, "__pi___kcfi_typeid_", 19)) return true;
        if (starts_with(name, len, "__kvm_nvhe_$", 12)) return true;
        if (starts_with(name, len, "__kvm_nvhe_.L", 13)) return true;
        if (starts_with(name, len, "__kvm_nvhe___kcfi_typeid_", 25)) return true;
        if (std::memchr(name, 'T', len) && std::strstr(name, "Thunk_") != nullptr) return true;
    }
    char last = name[len - 1];
    if (last == 'm' && ends_with(name, len, "_from_arm", 9)) return true;
    if (last == 'b' && ends_with(name, len, "_from_thumb", 11)) return true;
    if (last == 'r' && ends_with(name, len, "_veneer", 7)) return true;
    if (len == 2 && c0 == 'L' && name[1] == '0') return true;
    if (len == 10 && c0 == '_' && std::memcmp(name, "_SDA_BASE_", 10) == 0) return true;
    if (len == 11 && c0 == '_' && std::memcmp(name, "_SDA2_BASE_", 11) == 0) return true;
    if (std::memchr(name, '.', len) != nullptr) {
        if (std::strstr(name, ".long_branch.") != nullptr) return true;
        if (std::strstr(name, ".plt_branch.") != nullptr) return true;
    }
    return false;
}

bool kallsyms_may_be_provide_symbol(const char* name, size_t len) {
    if (len < 8 || name[0] != '_' || name[1] != '_') return false;
    if (std::memcmp(name + 2, "start_", 6) == 0) return true;
    if (std::memcmp(name + 2, "stop_", 5) == 0) return true;
    if (std::memcmp(name + 2, "end_", 4) == 0) return true;
    if (std::memcmp(name + len - 6, "_start", 6) == 0) return true;
    if (std::memcmp(name + len - 4, "_end", 4) == 0) return true;
    return false;
}

// ============================================================
// CUDA Kernels
// ============================================================
namespace {

__device__ __forceinline__ void st_u16(uint8_t* p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
}

__device__ __forceinline__ void st_u32(uint8_t* p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

__device__ __forceinline__ void st_u64(uint8_t* p, uint64_t v) {
    for (int i = 0; i < 8; ++i) p[i] = (uint8_t)((v >> (i * 8)) & 0xFFu);
}

__global__ void k_ksym_prep_tie(
    const KallsymsSymInput* __restrict__ syms,
    const char* __restrict__ name_blob,
    uint32_t* __restrict__ tie_keys,
    uint32_t* __restrict__ idx_out,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    const KallsymsSymInput s = syms[i];
    uint32_t is_weak = (s.flags >> 1) & 1u;
    uint32_t is_prov = (s.flags >> 2) & 1u;
    const char* p = name_blob + s.name_off;
    uint32_t underscores = 0;
    while (underscores < s.name_len && underscores < 127u && p[underscores] == '_')
        ++underscores;
    tie_keys[i] = (is_weak << 8) | (is_prov << 7) | underscores;
    idx_out[i] = i;
}

__global__ void k_ksym_gather_addr(
    const KallsymsSymInput* __restrict__ syms,
    const uint32_t* __restrict__ order,
    uint64_t* __restrict__ addrs_out,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    addrs_out[i] = syms[order[i]].addr;
}

__global__ void k_ksym_encoded_lens(
    const KallsymsSymInput* __restrict__ syms,
    const uint32_t* __restrict__ addr_order,
    uint32_t* __restrict__ enc_lens,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    uint32_t L = (uint32_t)syms[addr_order[i]].name_len + 1u;
    enc_lens[i] = (L <= 0x7Fu ? 1u : 2u) + L;
}

__global__ void k_ksym_find_rel_base(
    const KallsymsSymInput* __restrict__ syms,
    const uint32_t* __restrict__ addr_order,
    uint64_t* __restrict__ d_rel_base,
    uint32_t n,
    int absolute_percpu)
{
    if (threadIdx.x != 0 || blockIdx.x != 0) return;
    uint64_t base = 0;
    for (uint32_t i = 0; i < n; ++i) {
        const KallsymsSymInput& s = syms[addr_order[i]];
        if (!absolute_percpu || !(s.flags & 1u)) {
            base = s.addr;
            break;
        }
    }
    *d_rel_base = base;
}

__global__ void k_ksym_emit_static_headers(
    uint8_t* __restrict__ ks_base,
    uint32_t off_num_syms,
    uint32_t off_token_table,
    uint32_t off_token_index,
    uint32_t off_relative_base,
    uint32_t n,
    const uint64_t* __restrict__ d_rel_base)
{
    uint32_t i = threadIdx.x;
    if (i == 0) {
        st_u32(ks_base + off_num_syms, n);
        st_u64(ks_base + off_relative_base, *d_rel_base);
        ks_base[off_token_table + 0] = 0;
        st_u16(ks_base + off_token_index + 0, 0);
    }
    if (i >= 1 && i < 256) {
        uint32_t pos = 1u + (i - 1u) * 2u;
        ks_base[off_token_table + pos] = (uint8_t)i;
        ks_base[off_token_table + pos + 1] = 0;
        st_u16(ks_base + off_token_index + i * 2u, (uint16_t)pos);
    }
}

__global__ void k_ksym_emit_entries(
    uint8_t* __restrict__ ks_base,
    uint32_t off_names,
    uint32_t off_markers,
    uint32_t off_offsets,
    const KallsymsSymInput* __restrict__ syms,
    const char* __restrict__ name_blob,
    const uint32_t* __restrict__ addr_order,
    const uint32_t* __restrict__ name_offsets,
    const uint64_t* __restrict__ d_rel_base,
    uint32_t n,
    int absolute_percpu)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    const KallsymsSymInput s = syms[addr_order[i]];
    uint32_t noff = name_offsets[i];

    if ((i & 0xFFu) == 0u) {
        st_u32(ks_base + off_markers + (i >> 8) * 4u, noff);
    }

    uint8_t* dst = ks_base + off_names + noff;
    uint32_t L = (uint32_t)s.name_len + 1u;
    if (L <= 0x7Fu) {
        *dst++ = (uint8_t)L;
    } else {
        *dst++ = (uint8_t)((L & 0x7Fu) | 0x80u);
        *dst++ = (uint8_t)((L >> 7) & 0x7Fu);
    }
    *dst++ = (s.flags & 1u) && absolute_percpu ? (uint8_t)'A' : s.sym_type;
    const char* src = name_blob + s.name_off;
    for (uint32_t k = 0; k < s.name_len; ++k) {
        dst[k] = (uint8_t)src[k];
    }

    uint64_t rel_base = *d_rel_base;
    uint32_t off_val;
    if (!absolute_percpu) {
        off_val = (uint32_t)(s.addr - rel_base);
    } else if (s.flags & 1u) {
        off_val = (uint32_t)s.addr;
    } else {
        int64_t diff = (int64_t)rel_base - (int64_t)s.addr - 1;
        off_val = (uint32_t)(int32_t)diff;
    }
    st_u32(ks_base + off_offsets + i * 4u, off_val);
}

__device__ __forceinline__ uint64_t load_name_key64(const char* s, uint32_t len, uint32_t byte_start) {
    uint64_t k = 0;
    for (uint32_t b = 0; b < 8u; ++b) {
        uint32_t idx = byte_start + b;
        uint8_t c = (idx < len) ? (uint8_t)s[idx] : 0u;
        k = (k << 8) | (uint64_t)c;
    }
    return k;
}

__global__ void k_ksym_name_keys(
    const KallsymsSymInput* __restrict__ syms,
    const char* __restrict__ name_blob,
    const uint32_t* __restrict__ addr_order,
    const uint32_t* __restrict__ seq_in,
    uint64_t* __restrict__ keys_out,
    uint32_t* __restrict__ seq_out,
    uint32_t n,
    uint32_t byte_start)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    uint32_t seq = seq_in ? seq_in[i] : i;
    const KallsymsSymInput s = syms[addr_order[seq]];
    keys_out[i] = load_name_key64(name_blob + s.name_off, s.name_len, byte_start);
    if (seq_out) seq_out[i] = seq;
}

__device__ __forceinline__ bool same_32_prefix(
    const KallsymsSymInput* __restrict__ syms,
    const char* __restrict__ name_blob,
    const uint32_t* __restrict__ addr_order,
    uint32_t seq_a,
    uint32_t seq_b)
{
    const KallsymsSymInput sa = syms[addr_order[seq_a]];
    const KallsymsSymInput sb = syms[addr_order[seq_b]];
    if (sa.name_len <= 32u || sb.name_len <= 32u) return false;
    const char* pa = name_blob + sa.name_off;
    const char* pb = name_blob + sb.name_off;
    for (uint32_t k = 0; k < 32u; ++k) {
        if (pa[k] != pb[k]) return false;
    }
    return true;
}

__device__ __forceinline__ int dev_cmp_ksym_name(
    const KallsymsSymInput* __restrict__ syms,
    const char* __restrict__ name_blob,
    const uint32_t* __restrict__ addr_order,
    uint32_t seq_a,
    uint32_t seq_b)
{
    const KallsymsSymInput sa = syms[addr_order[seq_a]];
    const KallsymsSymInput sb = syms[addr_order[seq_b]];
    const char* pa = name_blob + sa.name_off;
    const char* pb = name_blob + sb.name_off;
    uint32_t ml = sa.name_len < sb.name_len ? sa.name_len : sb.name_len;
    for (uint32_t k = 32u; k < ml; ++k) {
        uint8_t ca = (uint8_t)pa[k];
        uint8_t cb = (uint8_t)pb[k];
        if (ca != cb) return (ca < cb) ? -1 : 1;
    }
    if (sa.name_len != sb.name_len) return (sa.name_len < sb.name_len) ? -1 : 1;
    return (seq_a < seq_b) ? -1 : (seq_a > seq_b ? 1 : 0);
}

// After 4-pass 32-byte exact GPU radix sort, only runs sharing >= 32 prefix bytes need tail refinement!
__global__ void k_ksym_refine_name_runs32(
    const KallsymsSymInput* __restrict__ syms,
    const char* __restrict__ name_blob,
    const uint32_t* __restrict__ addr_order,
    uint32_t* __restrict__ seqs,
    const uint64_t* __restrict__ key0,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    uint64_t my_k0 = key0[i];
    if (i + 1u >= n || key0[i + 1u] != my_k0) return;
    if (!same_32_prefix(syms, name_blob, addr_order, seqs[i], seqs[i + 1u])) return;
    if (i > 0u && key0[i - 1u] == my_k0 &&
        same_32_prefix(syms, name_blob, addr_order, seqs[i - 1u], seqs[i])) return;

    uint32_t end = i + 2u;
    while (end < n && key0[end] == my_k0 &&
           same_32_prefix(syms, name_blob, addr_order, seqs[i], seqs[end])) {
        ++end;
    }

    uint32_t len = end - i;
    for (uint32_t gap = len >> 1; gap > 0; gap >>= 1) {
        for (uint32_t a = i + gap; a < end; ++a) {
            uint32_t tmp = seqs[a];
            uint32_t b = a;
            while (b >= i + gap && dev_cmp_ksym_name(syms, name_blob, addr_order, tmp, seqs[b - gap]) < 0) {
                seqs[b] = seqs[b - gap];
                b -= gap;
            }
            seqs[b] = tmp;
        }
    }
}

__global__ void k_ksym_emit_seqs(
    uint8_t* __restrict__ ks_base,
    uint32_t off_seqs,
    const uint32_t* __restrict__ seqs,
    uint32_t n)
{
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    uint32_t s = seqs[i];
    uint8_t* dst = ks_base + off_seqs + i * 3u;
    dst[0] = (uint8_t)((s >> 16) & 0xFFu);
    dst[1] = (uint8_t)((s >> 8) & 0xFFu);
    dst[2] = (uint8_t)(s & 0xFFu);
}

} // namespace

bool gpu_generate_kallsyms_raw(
    uint8_t* d_out_img,
    uint64_t kallsyms_file_off,
    const KallsymsLayout& layout,
    const KallsymsSymInput* syms_ptr,
    uint32_t n,
    const char* name_blob_ptr,
    size_t name_blob_size,
    bool syms_already_pinned,
    bool absolute_percpu,
    std::string& err)
{
    uint8_t* d_ks = d_out_img + kallsyms_file_off;
    auto& pool = KernelLinkPool::instance();

    if (n == 0) {
        pool.ks_arena.reset(512);
        uint64_t* dp = pool.ks_arena.alloc<uint64_t>(1);
        cudaMemsetAsync(dp, 0, sizeof(uint64_t));
        k_ksym_emit_static_headers<<<1, 256>>>(
            d_ks, layout.off_num_syms, layout.off_token_table,
            layout.off_token_index, layout.off_relative_base, 0, dp);
        return cudaGetLastError() == cudaSuccess;
    }

    if (n > layout.reserved_num_syms) {
        err = "gpu_generate_kallsyms: symbol count exceeded reserved layout (" +
              std::to_string(n) + " > " + std::to_string(layout.reserved_num_syms) + ")";
        return false;
    }

    // Query max CUB temp bytes once
    size_t tb_u32 = 0, tb_u64 = 0, tb_scan = 0;
    gpu_prim::sort_pairs_u32(nullptr, tb_u32, nullptr, nullptr, nullptr, nullptr, n, 9);
    gpu_prim::sort_pairs_u64(nullptr, tb_u64, nullptr, nullptr, nullptr, nullptr, n);
    gpu_prim::exclusive_sum_u32(nullptr, tb_scan, nullptr, nullptr, n);
    size_t tb_max = tb_u32;
    if (tb_u64 > tb_max) tb_max = tb_u64;
    if (tb_scan > tb_max) tb_max = tb_scan;

    // Single arena reservation -> ZERO per-call cudaMalloc/cudaFree on warm runs!
    size_t blob_sz = name_blob_size ? name_blob_size : 64;
    size_t arena_need = (size_t)n * (sizeof(KallsymsSymInput) + 8 * sizeof(uint32_t) + 4 * sizeof(uint64_t)) +
                        blob_sz + tb_max + 16384;
    pool.ks_arena.reset(arena_need);

    KallsymsSymInput* d_syms = pool.ks_arena.alloc<KallsymsSymInput>(n);
    char* d_blob = pool.ks_arena.alloc<char>(blob_sz);
    uint32_t* tie_in = pool.ks_arena.alloc<uint32_t>(n);
    uint32_t* tie_out = pool.ks_arena.alloc<uint32_t>(n);
    uint32_t* idx0 = pool.ks_arena.alloc<uint32_t>(n);
    uint32_t* idx1 = pool.ks_arena.alloc<uint32_t>(n);
    uint32_t* addr_order = pool.ks_arena.alloc<uint32_t>(n);
    uint64_t* k64_in = pool.ks_arena.alloc<uint64_t>(n);
    uint64_t* k64_out = pool.ks_arena.alloc<uint64_t>(n);
    uint32_t* d_elens = pool.ks_arena.alloc<uint32_t>(n);
    uint32_t* d_noffs = pool.ks_arena.alloc<uint32_t>(n);
    uint64_t* d_rel_base = pool.ks_arena.alloc<uint64_t>(1);
    uint8_t*  d_cub_tmp = pool.ks_arena.alloc<uint8_t>(tb_max + 64);

    if (syms_already_pinned) {
        cudaMemcpyAsync(d_syms, syms_ptr, (size_t)n * sizeof(KallsymsSymInput), cudaMemcpyHostToDevice);
        if (name_blob_size > 0) cudaMemcpyAsync(d_blob, name_blob_ptr, name_blob_size, cudaMemcpyHostToDevice);
    } else {
        KallsymsSymInput* h_syms_pin = pool.h_ks_syms.ensure<KallsymsSymInput>(n);
        char* h_blob_pin = pool.h_ks_blob.ensure<char>(blob_sz);
        std::memcpy(h_syms_pin, syms_ptr, (size_t)n * sizeof(KallsymsSymInput));
        if (name_blob_size > 0) std::memcpy(h_blob_pin, name_blob_ptr, name_blob_size);
        cudaMemcpyAsync(d_syms, h_syms_pin, (size_t)n * sizeof(KallsymsSymInput), cudaMemcpyHostToDevice);
        if (name_blob_size > 0) cudaMemcpyAsync(d_blob, h_blob_pin, name_blob_size, cudaMemcpyHostToDevice);
    }

    const uint32_t blk = 256;
    const uint32_t grd = (n + blk - 1u) / blk;

    // 1. 2-pass stable radix sort by (addr, tie_key)
    k_ksym_prep_tie<<<grd, blk>>>(d_syms, d_blob, tie_in, idx0, n);
    gpu_prim::sort_pairs_u32(d_cub_tmp, tb_u32, tie_in, tie_out, idx0, idx1, n, 9);
    k_ksym_gather_addr<<<grd, blk>>>(d_syms, idx1, k64_in, n);
    gpu_prim::sort_pairs_u64(d_cub_tmp, tb_u64, k64_in, k64_out, idx1, addr_order, n);

    // 2. Find relative_base & exclusive scan encoded name lengths
    k_ksym_find_rel_base<<<1, 1>>>(d_syms, addr_order, d_rel_base, n, absolute_percpu ? 1 : 0);
    k_ksym_encoded_lens<<<grd, blk>>>(d_syms, addr_order, d_elens, n);
    gpu_prim::exclusive_sum_u32(d_cub_tmp, tb_scan, d_elens, d_noffs, n);

    // 3. Emit static headers, names, markers, offsets directly in VRAM
    k_ksym_emit_static_headers<<<1, 256>>>(
        d_ks, layout.off_num_syms, layout.off_token_table,
        layout.off_token_index, layout.off_relative_base, n, d_rel_base);

    k_ksym_emit_entries<<<grd, blk>>>(
        d_ks, layout.off_names, layout.off_markers, layout.off_offsets,
        d_syms, d_blob, addr_order, d_noffs, d_rel_base, n, absolute_percpu ? 1 : 0);

    // 4. 4-pass 32-byte exact GPU radix sort for kallsyms_seqs_of_names + tail refinement
    uint32_t* seqA = idx0;
    uint32_t* seqB = idx1;
    // Pass 1: bytes [24..31]
    k_ksym_name_keys<<<grd, blk>>>(d_syms, d_blob, addr_order, nullptr, k64_in, seqA, n, 24u);
    gpu_prim::sort_pairs_u64(d_cub_tmp, tb_u64, k64_in, k64_out, seqA, seqB, n);
    // Pass 2: bytes [16..23]
    k_ksym_name_keys<<<grd, blk>>>(d_syms, d_blob, addr_order, seqB, k64_in, nullptr, n, 16u);
    gpu_prim::sort_pairs_u64(d_cub_tmp, tb_u64, k64_in, k64_out, seqB, seqA, n);
    // Pass 3: bytes [8..15]
    k_ksym_name_keys<<<grd, blk>>>(d_syms, d_blob, addr_order, seqA, k64_in, nullptr, n, 8u);
    gpu_prim::sort_pairs_u64(d_cub_tmp, tb_u64, k64_in, k64_out, seqA, seqB, n);
    // Pass 4: bytes [0..7]
    k_ksym_name_keys<<<grd, blk>>>(d_syms, d_blob, addr_order, seqB, k64_in, nullptr, n, 0u);
    gpu_prim::sort_pairs_u64(d_cub_tmp, tb_u64, k64_in, k64_out, seqB, seqA, n);

    k_ksym_refine_name_runs32<<<grd, blk>>>(d_syms, d_blob, addr_order, seqA, k64_out, n);
    k_ksym_emit_seqs<<<grd, blk>>>(d_ks, layout.off_seqs_of_names, seqA, n);

    cudaError_t ce = cudaGetLastError();
    if (ce != cudaSuccess) {
        err = std::string("CUDA error in gpu_generate_kallsyms: ") + cudaGetErrorString(ce);
        return false;
    }
    return true;
}

} // namespace gpucc::klink
