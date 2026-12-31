#pragma once
#include "core/elf_format.hpp"
#include "core/ir_op.hpp"
#include <cstddef>
#include <cstdint>
#include <string>

const char* ir_opcode_name(uint8_t op);

bool verify_ir_function(
    const char* func_name,
    const IrFuncMeta& meta,
    uint32_t arena_cap,
    const IrOp* ops,
    std::string& err_out);

bool verify_elf64_obj(
    const uint8_t* buf,
    size_t size,
    std::string& err_out);
