#pragma once
#include "linker/gpu_linker_types.hpp"
#include <cstdint>
#include <vector>

namespace gpu_linker {

// ============================================================
// Public Entrypoint Callable by Driver or Standalone gpucc-ld
// ============================================================
bool gpu_link_elf64(const GpuLinkRequest& req, GpuLinkResult& res);

// ============================================================
// Internal CUDA Pipeline Stages (implemented in .cu TUs)
// ============================================================

// Stage 1 (gpu_elf_index.cu):
// Parse all ET_REL objects directly inside d_obj_blob in GPU VRAM.
struct GpuIndexOutput {
    GpuObjMeta*   d_objs        = nullptr;
    GpuInSec*     d_in_secs     = nullptr;
    GpuInSym*     d_in_syms     = nullptr;
    GpuRelocWork* d_relocs      = nullptr;
    uint32_t      num_objs      = 0;
    uint32_t      total_secs    = 0;
    uint32_t      total_syms    = 0;
    uint32_t      total_relocs  = 0;

    // Host mirrors populated for compact orchestration
    std::vector<GpuObjMeta>   h_objs;
    std::vector<GpuInSec>     h_in_secs;
    std::vector<GpuInSym>     h_in_syms;
    std::vector<GpuRelocWork> h_relocs;

    void release_device();
};

bool gpu_elf_index_objects(
    const uint8_t*                d_obj_blob,
    size_t                        blob_size,
    const std::vector<uint64_t>&  obj_offsets,
    const std::vector<uint64_t>&  obj_sizes,
    GpuIndexOutput&               out,
    std::string&                  err_msg);

// Stage 2 (gpu_sym_resolve.cu):
// Parallel GPU open-addressing global symbol table construction,
// priority resolution (Strong > Weak > COMMON > StrongUndef > WeakUndef),
// duplicate detection, and live-relocation reference/GOT/PLT/COPY classification.
struct GpuSymResolveOutput {
    GpuGlobalSym* d_global_syms   = nullptr;
    uint32_t      num_global_syms = 0;

    std::vector<GpuGlobalSym> h_global_syms;

    void release_device();
};

bool gpu_sym_resolve_all(
    const uint8_t*       d_obj_blob,
    GpuIndexOutput&      idx,
    const uint8_t*       h_sec_live_mask, // [total_secs]: 1 if live SHF_ALLOC section, 0 otherwise
    GpuSymResolveOutput& out,
    std::string&         err_msg);

// Stage 3 (gpu_reloc_patch.cu):
// Parallel GPU output buffer initialization (0x90 for RX, 0x00 for RO/RW),
// 82-SM uint4 vectorized section scatter, and parallel x86_64 relocation patching.
struct GpuPatchStats {
    uint32_t num_relocs_patched  = 0;
    uint32_t num_got_relaxations = 0;
    std::vector<GpuRelocErr> errors;
};

bool gpu_scatter_and_patch(
    const uint8_t*               d_obj_blob,
    const GpuIndexOutput&        idx,
    const GpuSymResolveOutput&   symres,
    const std::vector<GpuInSec>& h_in_secs_laid_out,
    const std::vector<GpuInSym>& h_in_syms_updated,
    const std::vector<GpuGlobalSym>& h_global_syms_resolved,
    const GpuPatchParams&        params,
    uint64_t                     rx_file_start,
    uint64_t                     rx_file_end,
    std::vector<uint8_t>&        h_out_image, // Pre-allocated output buffer (headers/tables overlaid after or before)
    GpuPatchStats&               patch_stats,
    std::string&                 err_msg);

} // namespace gpu_linker
