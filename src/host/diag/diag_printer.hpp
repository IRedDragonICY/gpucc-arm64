#pragma once
#include "core/compiler_api.hpp"
#include "core/diag.hpp"
#include "core/types.hpp"
#include <cstdint>
#include <vector>

// Resolve and print GPU diagnostic records in standard GCC/Clang format:
//   <file>:<line>:<col>: error: <msg>
//    <line> | <source line>
//           |      ^~~~
// Marks tu_failed[tu] = 1 for every TU in [0, num_tus) that received an error
// (or a warning promoted by CF_WERROR).
// Returns true if any error was emitted.
bool print_gpu_diagnostics(
    const GpuDiagArena& diag,
    uint32_t raw_cnt,
    const GpuVfs& vfs,
    const TokenStreamSoA& ts,
    const GpuPchContext* pch,
    uint32_t compile_flags,
    uint32_t num_tus,
    std::vector<uint8_t>& tu_failed);
