#pragma once
#include "core/compiler_api.hpp"
#include "host/asm/gas_serialize.hpp"
#include <cstdint>
#include <memory>
#include <vector>

namespace arch_d {

void attach_hybrid_finalizer(
    CompiledObjResult& out,
    uint32_t num_tus,
    bool used_pinned,
    host_asm::MiniGasWavePack&& mini_pack,
    std::vector<host_asm::TuAsmInput>&& full_asm_inputs,
    std::shared_ptr<std::vector<char>> lazy_pch_src);

} // namespace arch_d
