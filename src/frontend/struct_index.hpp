#pragma once
#include "core/types.hpp"
#include "core/diag.hpp"
#include <cstdint>

void run_gpu_structural_indexer(
    TokenStreamSoA& ts,
    TuDesc* d_tus, uint32_t num_tus,
    double& out_ms,
    const GpuDiagArena* diag = nullptr);

void idx_release_cache();
