#pragma once
#include "host/asm/mini_elf_builder.hpp"
#include <cstdint>
#include <string_view>

namespace host_mini_asm {

// Returns true if the inline asm block is fully assembled in-process.
// If `emit` is true, writes machine bytes & relocs into `elf` (starting in `cur_sec_idx`)
// and records C-label fixups in `fctx`. Otherwise performs a fast dry-run check.
bool match_or_emit_inline_asm(
    std::string_view raw,
    bool emit,
    uint32_t cur_sec_idx,
    HostX64Enc* enc,
    MiniElfBuilder* elf,
    MiniFuncAsmCtx* fctx = nullptr);

} // namespace host_mini_asm
