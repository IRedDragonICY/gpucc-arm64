#pragma once
#include "core/types.hpp"
#include "core/diag.hpp"
#include "frontend/preprocess/pp_types.cuh"
#include <cstdint>
#include <vector>

struct PpSourceMapSnapshot {
    uint32_t num_tus = 0;
    uint32_t total_chunks = 0;
    std::vector<uint32_t>     tu_coff;     // [num_tus + 1]
    std::vector<PpChunk>      flat_chunks; // [total_chunks]
    std::vector<uint32_t>     cout_off;    // [total_chunks + 1]
    std::vector<uint32_t>     cout_len;    // [total_chunks]
    std::vector<PpVFileEntry> vfiles;      // [num_vfiles]
    std::vector<char>         vfile_text;  // [vfile_text_used]
};

bool pp_fetch_source_map_snapshot(PpSourceMapSnapshot& out);

void pp_invalidate_cache();
void pp_release_cache();

void run_gpu_preprocessor(
    const GpuVfs& vfs,
    TuDesc* d_tus, uint32_t num_tus,
    TokenStreamSoA& ts,
    double& out_ms,
    bool save_as_pchs = false,
    const int8_t* d_tu_pch_id = nullptr,
    const GpuDiagArena* diag = nullptr,
    uint32_t compile_flags = 0);

void run_gpu_pp_refresh_pch_states(
    const GpuVfs& vfs,
    TuDesc* d_pch_tus, uint32_t num_pchs,
    double& out_ms);
