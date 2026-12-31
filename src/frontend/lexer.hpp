#pragma once
#include "core/types.hpp"
#include "core/diag.hpp"
#include <cstdint>

void run_gpu_data_parallel_lexer(
    TokenStreamSoA& ts,
    TuDesc* d_tus, uint32_t num_tus,
    double& out_dfa_ms, double& out_tok_ms,
    const GpuDiagArena* diag = nullptr,
    uint32_t compile_flags = 0);

void lex_release_cache();
