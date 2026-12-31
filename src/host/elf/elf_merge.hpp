#pragma once
#include "core/elf_format.hpp"
#include <cstddef>
#include <cstdint>
#include <vector>

namespace host_elf {

inline uint64_t align_up64(uint64_t v, uint64_t al) {
    if (al <= 1) return v;
    return (v + al - 1) & ~(al - 1);
}

// Fast in-memory ELF64 relocatable object (.o) merger.
// Merges A (GPU-compiled ELF64 .o) + B (Mini-GAS / in-proc inline-asm .o).
bool merge_elf64_objs(
    const uint8_t* a_buf, size_t a_sz,
    const uint8_t* b_buf, size_t b_sz,
    std::vector<uint8_t>& out);

} // namespace host_elf
