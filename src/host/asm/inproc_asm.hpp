#pragma once
#include "host/asm/gas_serialize.hpp"
#include <cstdint>
#include <vector>

namespace host_asm {

bool can_assemble_mini_func_inproc(const MiniGasWavePack& pack, const MiniFuncDesc& fd);

bool assemble_mini_funcs_inproc(
    const MiniGasWavePack& pack,
    const MiniTuSlice& sl,
    const std::vector<uint32_t>& func_idxs,
    const std::vector<uint32_t>& alias_idxs,
    std::vector<uint8_t>& out_obj);

} // namespace host_asm
