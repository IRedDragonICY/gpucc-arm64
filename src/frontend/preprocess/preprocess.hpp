#pragma once
#include "core/types.hpp"
#include <cstdint>

void pp_invalidate_cache();
void pp_release_cache();

void run_gpu_preprocessor(
    const GpuVfs& vfs,
    TuDesc* d_tus, uint32_t num_tus,
    TokenStreamSoA& ts,
    double& out_ms,
    bool save_as_pchs = false,
    const int8_t* d_tu_pch_id = nullptr);

void run_gpu_pp_refresh_pch_states(
    const GpuVfs& vfs,
    TuDesc* d_pch_tus, uint32_t num_pchs,
    double& out_ms);
