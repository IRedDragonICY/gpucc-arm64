#include "host/asm/att_encoder.hpp"
#include "host/asm/att_parser.hpp"
#include <string>
#include <vector>

namespace host_mini_asm {
namespace detail {
namespace {

bool emit_extable_type_reg(std::string_view ops_sv, const ExprCtx& ctx, MiniAsOut& out) {
    std::vector<std::string_view> parts;
    if (!split_operands(ops_sv, parts) || parts.size() != 2) return false;
    int regnr = -1;
    int64_t type_v = 0;
    bool got_r = false, got_t = false;
    for (auto p : parts) {
        auto eq = p.find('=');
        if (eq == std::string_view::npos) return false;
        auto k = trim_sv(p.substr(0, eq));
        auto v = trim_sv(p.substr(eq + 1));
        if (k == "reg") {
            RegInfo ri = parse_reg(v);
            if (ri.cls != RC_GPR || (ri.size != 4 && ri.size != 8)) return false;
            regnr = ri.num;
            got_r = true;
        } else if (k == "type") {
            AsmVal tv;
            if (!eval_expr(v, ctx, tv) || tv.kind != VK_ABS) return false;
            type_v = tv.val;
            got_t = true;
        } else return false;
    }
    if (!got_r || !got_t) return false;
    out.emit32((uint32_t)(int32_t)(type_v + ((int64_t)regnr << 8)));
    return true;
}

bool emit_zero_op_insn(std::string_view mn, MiniAsOut& out) {
    struct ZeroOp { const char* name; uint8_t len; uint8_t b[3]; };
    static const ZeroOp TABLE[] = {
        {"nop",1,{0x90}}, {"pause",2,{0xF3,0x90}}, {"sti",1,{0xFB}}, {"cli",1,{0xFA}},
        {"hlt",1,{0xF4}}, {"int3",1,{0xCC}}, {"ret",1,{0xC3}}, {"retq",1,{0xC3}},
        {"leave",1,{0xC9}}, {"pushf",1,{0x9C}}, {"pushfq",1,{0x9C}}, {"popf",1,{0x9D}},
        {"popfq",1,{0x9D}}, {"iretq",2,{0x48,0xCF}}, {"cqto",2,{0x48,0x99}}, {"cltd",1,{0x99}},
        {"fwait",1,{0x9B}}, {"fninit",2,{0xDB,0xE3}}, {"fnclex",2,{0xDB,0xE2}},
        {"emms",2,{0x0F,0x77}}, {"ud2",2,{0x0F,0x0B}}, {"wbinvd",2,{0x0F,0x09}},
        {"wrmsr",2,{0x0F,0x30}}, {"rdtsc",2,{0x0F,0x31}}, {"rdmsr",2,{0x0F,0x32}},
        {"rdpmc",2,{0x0F,0x33}}, {"cpuid",2,{0x0F,0xA2}},
        {"lfence",3,{0x0F,0xAE,0xE8}}, {"mfence",3,{0x0F,0xAE,0xF0}}, {"sfence",3,{0x0F,0xAE,0xF8}},
        {"clac",3,{0x0F,0x01,0xCA}}, {"stac",3,{0x0F,0x01,0xCB}},
        {"xgetbv",3,{0x0F,0x01,0xD0}}, {"xsetbv",3,{0x0F,0x01,0xD1}},
        {"swapgs",3,{0x0F,0x01,0xF8}}, {"rdtscp",3,{0x0F,0x01,0xF9}},
        {"movsb",1,{0xA4}}, {"movsw",1,{0xA5}}, {"movsl",1,{0xA5}}, {"movsq",2,{0x48,0xA5}},
        {"stosb",1,{0xAA}}, {"stosw",1,{0xAB}}, {"stosl",1,{0xAB}}, {"stosq",2,{0x48,0xAB}},
        {"insb",1,{0x6C}}, {"insw",1,{0x6D}}, {"insl",1,{0x6D}},
        {"outsb",1,{0x6E}}, {"outsw",1,{0x6F}}, {"outsl",1,{0x6F}},
    };
    for (const auto& e : TABLE) {
        if (mn == e.name) {
            for (uint8_t i = 0; i < e.len; i++) out.emit8(e.b[i]);
            return true;
        }
    }
    return false;
}

bool emit_branch_or_call_insn(std::string_view mn, const AsmOperand& a, MiniAsOut& out) {
    if (a.is_indirect) {
        if (mn == "call" || mn == "callq") {
            if (a.kind == OP_REG && a.reg.cls == RC_GPR && a.reg.size == 8) {
                out.rex(false, 0, 0, a.reg.num); out.emit8(0xFF); out.modrm(3, 2, a.reg.num); return true;
            }
            if (a.kind == OP_MEM) {
                emit_rex_for_rm(out, 4, 0, a); out.emit8(0xFF); return emit_modrm_rm(out, 2, a);
            }
        }
        if (mn == "jmp" || mn == "jmpq") {
            if (a.kind == OP_REG && a.reg.cls == RC_GPR && a.reg.size == 8) {
                out.rex(false, 0, 0, a.reg.num); out.emit8(0xFF); out.modrm(3, 4, a.reg.num); return true;
            }
            if (a.kind == OP_MEM) {
                emit_rex_for_rm(out, 4, 0, a); out.emit8(0xFF); return emit_modrm_rm(out, 4, a);
            }
        }
        return false;
    }
    if (a.kind != OP_BRANCH) return false;
    uint32_t rtype = R_X86_64_PC32;
    if (mn == "call" || mn == "callq") {
        out.emit8(0xE8);
        rtype = R_X86_64_PLT32;
    } else if (mn == "jmp" || mn == "jmpq") {
        out.emit8(0xE9);
    } else {
        int cc = parse_cc_suffix(mn.substr(1));
        if (cc < 0) return false;
        out.emit8(0x0F);
        out.emit8((uint8_t)(0x80 + cc));
    }
    uint32_t roff = out.pos();
    const AsmVal& v = a.imm;
    if (v.unresolved) { out.emit32(0); return true; }
    if (v.kind == VK_SEC_OFF) {
        if (v.sec_idx == out.cur_sec) {
            int64_t rel = v.val - (int64_t)(roff + 4);
            out.emit32((uint32_t)(int32_t)rel);
        } else {
            out.add_reloc_sec(roff, v.sec_idx, R_X86_64_PC32, v.val - 4);
            out.emit32(0);
        }
        return true;
    }
    if (v.kind == VK_CLBL_OFF) {
        out.add_clbl_fixup(roff, v.sym, v.val - 4, R_X86_64_PC32);
        out.emit32(0);
        return true;
    }
    if (v.kind == VK_SYM_OFF) {
        out.add_reloc_sym(roff, v.sym, rtype, v.val - 4);
        out.emit32(0);
        return true;
    }
    return false;
}

bool emit_unary_insn(std::string_view mn, const AsmOperand& a, MiniAsOut& out) {
    if (mn == "push" || mn == "pushq") {
        if (a.kind == OP_REG && a.reg.cls == RC_GPR && a.reg.size == 8) {
            if (a.reg.num >= 8) out.emit8(0x41);
            out.emit8((uint8_t)(0x50 + (a.reg.num & 7)));
            return true;
        }
        if (a.kind == OP_MEM) { emit_rex_for_rm(out, 4, 0, a); out.emit8(0xFF); return emit_modrm_rm(out, 6, a); }
        if (a.kind == OP_IMM) {
            if (a.imm.kind == VK_ABS && !a.imm.unresolved && a.imm.val >= -128 && a.imm.val <= 127) {
                out.emit8(0x6A); out.emit8((uint8_t)(int8_t)a.imm.val); return true;
            }
            out.emit8(0x68);
            uint32_t roff = out.pos();
            if (a.imm.unresolved) { out.emit32(0); return true; }
            if (a.imm.kind == VK_ABS) { out.emit32((uint32_t)(int32_t)a.imm.val); return true; }
            if (a.imm.kind == VK_SEC_OFF) { out.add_reloc_sec(roff, a.imm.sec_idx, R_X86_64_32S, a.imm.val); out.emit32(0); return true; }
            if (a.imm.kind == VK_SYM_OFF) { out.add_reloc_sym(roff, a.imm.sym, R_X86_64_32S, a.imm.val); out.emit32(0); return true; }
        }
        return false;
    }
    if (mn == "pop" || mn == "popq") {
        if (a.kind == OP_REG && a.reg.cls == RC_GPR && a.reg.size == 8) {
            if (a.reg.num >= 8) out.emit8(0x41);
            out.emit8((uint8_t)(0x58 + (a.reg.num & 7)));
            return true;
        }
        if (a.kind == OP_MEM) { emit_rex_for_rm(out, 4, 0, a); out.emit8(0x8F); return emit_modrm_rm(out, 0, a); }
        return false;
    }

    uint8_t sz = 0;
    if (split_mn_size(mn, "inc", sz) || split_mn_size(mn, "dec", sz)) {
        uint8_t ext = (mn[0] == 'i') ? 0 : 1;
        if (sz == 0 && a.kind == OP_REG) sz = a.reg.size;
        if (sz == 0) return false;
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, 0, a, sz == 1);
        out.emit8(sz == 1 ? 0xFE : 0xFF);
        return emit_modrm_rm(out, ext, a);
    }

    int u_ext = -1;
    if (split_mn_size(mn, "not", sz)) u_ext = 2;
    else if (split_mn_size(mn, "neg", sz)) u_ext = 3;
    else if (split_mn_size(mn, "mul", sz)) u_ext = 4;
    else if (split_mn_size(mn, "imul", sz)) u_ext = 5;
    else if (split_mn_size(mn, "div", sz)) u_ext = 6;
    else if (split_mn_size(mn, "idiv", sz)) u_ext = 7;
    if (u_ext >= 0) {
        if (sz == 0 && a.kind == OP_REG) sz = a.reg.size;
        if (sz == 0) return false;
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, 0, a, sz == 1);
        out.emit8(sz == 1 ? 0xF6 : 0xF7);
        return emit_modrm_rm(out, (uint8_t)u_ext, a);
    }

    if (a.kind == OP_MEM) {
        struct MemSysOp { const char* name; uint8_t rsz; uint8_t op1; uint8_t op2; uint8_t ext; };
        static const MemSysOp SYS_MEM[] = {
            {"cmpxchg16b", 8, 0x0F, 0xC7, 1},
            {"sgdt",       4, 0x0F, 0x01, 0}, {"sidt",       4, 0x0F, 0x01, 1},
            {"lgdt",       4, 0x0F, 0x01, 2}, {"lidt",       4, 0x0F, 0x01, 3},
            {"invlpg",     4, 0x0F, 0x01, 7},
            {"fxsave",     4, 0x0F, 0xAE, 0}, {"fxsaveq",    8, 0x0F, 0xAE, 0},
            {"fxrstor",    4, 0x0F, 0xAE, 1}, {"fxrstorq",   8, 0x0F, 0xAE, 1},
            {"ldmxcsr",    4, 0x0F, 0xAE, 2}, {"clflush",    4, 0x0F, 0xAE, 7},
            {"fnstcw",     4, 0xD9, 0x00, 7}, {"fnstsw",     4, 0xDD, 0x00, 7},
            {"prefetchnta",4, 0x0F, 0x18, 0}, {"prefetcht0", 4, 0x0F, 0x18, 1},
            {"prefetcht1", 4, 0x0F, 0x18, 2}, {"prefetcht2", 4, 0x0F, 0x18, 3},
            {"prefetchw",  4, 0x0F, 0x0D, 1},
        };
        for (const auto& e : SYS_MEM) {
            if (mn == e.name) {
                emit_rex_for_rm(out, e.rsz, 0, a);
                out.emit8(e.op1);
                if (e.op2) out.emit8(e.op2);
                return emit_modrm_rm(out, e.ext, a);
            }
        }
        if ((mn == "ljmp" || mn == "ljmpl") && a.is_indirect) {
            emit_rex_for_rm(out, 4, 0, a); out.emit8(0xFF); return emit_modrm_rm(out, 5, a);
        }
        if (!a.is_indirect) {
            struct X87MemOp { const char* name; uint8_t op; uint8_t ext; };
            static const X87MemOp X87[] = {
                {"fildl",0xDB,0}, {"fistpl",0xDB,3}, {"fldl",0xDD,0}, {"fstpl",0xDD,3},
                {"fmull",0xDC,1}, {"fdivl",0xDC,6}, {"flds",0xD9,0}, {"fstps",0xD9,3},
            };
            for (const auto& e : X87) {
                if (mn == e.name) { emit_rex_for_rm(out, 4, 0, a); out.emit8(e.op); return emit_modrm_rm(out, e.ext, a); }
            }
        }
    }

    if ((a.kind == OP_REG || a.kind == OP_MEM)) {
        if (mn == "lldt" || mn == "ltr" || mn == "verw") {
            uint8_t ext = (mn == "lldt") ? 2 : (mn == "ltr") ? 3 : 5;
            emit_rex_for_rm(out, 4, 0, a); out.emit8(0x0F); out.emit8(0x00); return emit_modrm_rm(out, ext, a);
        }
        if (mn == "sldt" || mn == "str") {
            uint8_t ext = (mn == "sldt") ? 0 : 1;
            if (a.kind == OP_REG && a.reg.size == 2) out.emit8(0x66);
            emit_rex_for_rm(out, 4, 0, a); out.emit8(0x0F); out.emit8(0x00); return emit_modrm_rm(out, ext, a);
        }
    }
    if ((mn == "rdfsbase" || mn == "rdgsbase" || mn == "wrfsbase" || mn == "wrgsbase") &&
        a.kind == OP_REG && a.reg.cls == RC_GPR && (a.reg.size == 4 || a.reg.size == 8)) {
        uint8_t ext = (mn == "rdfsbase") ? 0 : (mn == "rdgsbase") ? 1 : (mn == "wrfsbase") ? 2 : 3;
        out.emit8(0xF3); out.rex(a.reg.size == 8, 0, 0, a.reg.num); out.emit8(0x0F); out.emit8(0xAE);
        out.modrm(3, ext, a.reg.num);
        return true;
    }
    if ((mn == "rdrand" || mn == "rdseed") && a.kind == OP_REG && a.reg.cls == RC_GPR && a.reg.size >= 2) {
        uint8_t ext = (mn == "rdrand") ? 6 : 7;
        if (a.reg.size == 2) out.emit8(0x66);
        out.rex(a.reg.size == 8, 0, 0, a.reg.num); out.emit8(0x0F); out.emit8(0xC7);
        out.modrm(3, ext, a.reg.num);
        return true;
    }
    if (mn == "tpause" && a.kind == OP_REG && a.reg.cls == RC_GPR && a.reg.size == 4) {
        out.emit8(0x66); out.rex(false, 0, 0, a.reg.num); out.emit8(0x0F); out.emit8(0xAE);
        out.modrm(3, 6, a.reg.num);
        return true;
    }
    return false;
}

bool emit_two_op_mov(std::string_view mn, uint8_t sz, const AsmOperand& src, const AsmOperand& dst, MiniAsOut& out) {
    if (mn == "movabs" || mn == "movabsq") sz = 8;
    if (src.kind == OP_REG && src.reg.cls == RC_GPR && dst.kind == OP_REG && dst.reg.cls == RC_CR) {
        out.rex(false, dst.reg.num, 0, src.reg.num); out.emit8(0x0F); out.emit8(0x22); out.modrm(3, dst.reg.num, src.reg.num); return true;
    }
    if (src.kind == OP_REG && src.reg.cls == RC_CR && dst.kind == OP_REG && dst.reg.cls == RC_GPR) {
        out.rex(false, src.reg.num, 0, dst.reg.num); out.emit8(0x0F); out.emit8(0x20); out.modrm(3, src.reg.num, dst.reg.num); return true;
    }
    if (src.kind == OP_REG && src.reg.cls == RC_GPR && dst.kind == OP_REG && dst.reg.cls == RC_DR) {
        out.rex(false, dst.reg.num, 0, src.reg.num); out.emit8(0x0F); out.emit8(0x23); out.modrm(3, dst.reg.num, src.reg.num); return true;
    }
    if (src.kind == OP_REG && src.reg.cls == RC_DR && dst.kind == OP_REG && dst.reg.cls == RC_GPR) {
        out.rex(false, src.reg.num, 0, dst.reg.num); out.emit8(0x0F); out.emit8(0x21); out.modrm(3, src.reg.num, dst.reg.num); return true;
    }
    if (dst.kind == OP_REG && dst.reg.cls == RC_SEG && (src.kind == OP_REG || src.kind == OP_MEM)) {
        emit_rex_for_rm(out, 4, 0, src); out.emit8(0x8E); return emit_modrm_rm(out, dst.reg.num, src);
    }
    if (src.kind == OP_REG && src.reg.cls == RC_SEG && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
        uint8_t dsz = sz ? sz : (dst.kind == OP_REG ? dst.reg.size : 2);
        if (dsz == 2 && dst.kind == OP_REG) out.emit8(0x66);
        emit_rex_for_rm(out, dsz == 8 ? 8 : 4, 0, dst); out.emit8(0x8C); return emit_modrm_rm(out, src.reg.num, dst);
    }
    if (sz == 0) {
        if (src.kind == OP_REG) sz = src.reg.size;
        else if (dst.kind == OP_REG) sz = dst.reg.size;
    }
    if (sz == 0) return false;
    if (src.kind == OP_REG && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, src.reg.num, dst, sz == 1, src.reg.cls == RC_GPR);
        out.emit8(sz == 1 ? 0x88 : 0x89);
        return emit_modrm_rm(out, src.reg.num, dst);
    }
    if (src.kind == OP_MEM && dst.kind == OP_REG) {
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, dst.reg.num, src, sz == 1, dst.reg.cls == RC_GPR);
        out.emit8(sz == 1 ? 0x8A : 0x8B);
        return emit_modrm_rm(out, dst.reg.num, src);
    }
    if (src.kind == OP_IMM && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
        if (dst.kind == OP_REG && sz == 8 &&
            (mn == "movabs" || mn == "movabsq" ||
             (src.imm.kind == VK_ABS && (src.imm.val > 2147483647LL || src.imm.val < -2147483648LL))))
        {
            if (src.imm.kind != VK_ABS) return false;
            out.rex(true, 0, 0, dst.reg.num);
            out.emit8((uint8_t)(0xB8 + (dst.reg.num & 7)));
            out.emit64((uint64_t)src.imm.val);
            return true;
        }
        if (dst.kind == OP_REG && src.imm.kind == VK_ABS && sz <= 4) {
            if (sz == 2) out.emit8(0x66);
            out.rex(false, 0, 0, dst.reg.num, sz == 1 && dst.reg.cls == RC_GPR && dst.reg.num >= 4);
            out.emit8((uint8_t)((sz == 1 ? 0xB0 : 0xB8) + (dst.reg.num & 7)));
            if (sz == 1) out.emit8((uint8_t)src.imm.val);
            else if (sz == 2) out.emit16((uint16_t)src.imm.val);
            else out.emit32((uint32_t)src.imm.val);
            return true;
        }
        int imm_sz = (sz == 8) ? 4 : sz;
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, 0, dst, sz == 1);
        out.emit8(sz == 1 ? 0xC6 : 0xC7);
        if (!emit_modrm_rm(out, 0, dst, imm_sz)) return false;
        uint32_t roff = out.pos();
        if (src.imm.kind == VK_ABS) {
            if (imm_sz == 1) out.emit8((uint8_t)src.imm.val);
            else if (imm_sz == 2) out.emit16((uint16_t)src.imm.val);
            else out.emit32((uint32_t)src.imm.val);
            return true;
        }
        if (imm_sz == 4 && src.imm.kind == VK_SYM_OFF) {
            out.add_reloc_sym(roff, src.imm.sym, sz == 8 ? R_X86_64_32S : R_X86_64_32, src.imm.val);
            out.emit32(0);
            return true;
        }
    }
    return false;
}

bool emit_two_op_alu(int alu_grp, uint8_t sz, const AsmOperand& src, const AsmOperand& dst, MiniAsOut& out) {
    if (sz == 0) {
        if (src.kind == OP_REG) sz = src.reg.size;
        else if (dst.kind == OP_REG) sz = dst.reg.size;
    }
    if (sz == 0) return false;
    if (src.kind == OP_REG && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, src.reg.num, dst, sz == 1, src.reg.cls == RC_GPR);
        out.emit8((uint8_t)((alu_grp << 3) | (sz == 1 ? 0x00 : 0x01)));
        return emit_modrm_rm(out, src.reg.num, dst);
    }
    if (src.kind == OP_MEM && dst.kind == OP_REG) {
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, dst.reg.num, src, sz == 1, dst.reg.cls == RC_GPR);
        out.emit8((uint8_t)((alu_grp << 3) | (sz == 1 ? 0x02 : 0x03)));
        return emit_modrm_rm(out, dst.reg.num, src);
    }
    if (src.kind == OP_IMM && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
        if (src.imm.kind != VK_ABS) return false;
        int64_t v = src.imm.val;
        if (sz == 1) {
            emit_rex_for_rm(out, 1, 0, dst, true);
            if (dst.kind == OP_REG && dst.reg.num == 0 && dst.reg.cls == RC_GPR) {
                out.emit8((uint8_t)((alu_grp << 3) | 0x04));
                out.emit8((uint8_t)v);
                return true;
            }
            out.emit8(0x80);
            if (!emit_modrm_rm(out, (uint8_t)alu_grp, dst, 1)) return false;
            out.emit8((uint8_t)v);
            return true;
        }
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, 0, dst);
        if (v >= -128 && v <= 127) {
            out.emit8(0x83);
            if (!emit_modrm_rm(out, (uint8_t)alu_grp, dst, 1)) return false;
            out.emit8((uint8_t)(int8_t)v);
            return true;
        }
        int imm_sz = (sz == 2) ? 2 : 4;
        if (dst.kind == OP_REG && dst.reg.num == 0) {
            out.emit8((uint8_t)((alu_grp << 3) | 0x05));
            if (imm_sz == 2) out.emit16((uint16_t)v); else out.emit32((uint32_t)v);
            return true;
        }
        out.emit8(0x81);
        if (!emit_modrm_rm(out, (uint8_t)alu_grp, dst, imm_sz)) return false;
        if (imm_sz == 2) out.emit16((uint16_t)v); else out.emit32((uint32_t)v);
        return true;
    }
    return false;
}

bool emit_two_op_insn(std::string_view mn, const AsmOperand& src, const AsmOperand& dst, MiniAsOut& out) {
    if (has_hi8_conflict(src, dst)) return false;

    uint8_t sz = 0;
    if (mn == "movabs" || mn == "movabsq" || split_mn_size(mn, "mov", sz)) {
        return emit_two_op_mov(mn, sz, src, dst, out);
    }
    if ((mn == "movnti" || mn == "movntil" || mn == "movntiq") && src.kind == OP_REG && dst.kind == OP_MEM) {
        uint8_t nsz = (mn == "movntil") ? 4 : (mn == "movntiq") ? 8 : src.reg.size;
        if (nsz != 4 && nsz != 8) return false;
        emit_rex_for_rm(out, nsz, src.reg.num, dst);
        out.emit8(0x0F); out.emit8(0xC3);
        return emit_modrm_rm(out, src.reg.num, dst);
    }
    if ((mn == "lea" || mn == "leaq" || mn == "leal") && src.kind == OP_MEM && dst.kind == OP_REG) {
        uint8_t lsz = (mn == "leal") ? 4 : (mn == "leaq") ? 8 : dst.reg.size;
        if (lsz != 4 && lsz != 8) return false;
        emit_rex_for_rm(out, lsz, dst.reg.num, src);
        out.emit8(0x8D);
        return emit_modrm_rm(out, dst.reg.num, src);
    }

    int alu_grp = -1;
    if (split_mn_size(mn, "add", sz)) alu_grp = 0;
    else if (split_mn_size(mn, "or", sz)) alu_grp = 1;
    else if (split_mn_size(mn, "adc", sz)) alu_grp = 2;
    else if (split_mn_size(mn, "sbb", sz)) alu_grp = 3;
    else if (split_mn_size(mn, "and", sz)) alu_grp = 4;
    else if (split_mn_size(mn, "sub", sz)) alu_grp = 5;
    else if (split_mn_size(mn, "xor", sz)) alu_grp = 6;
    else if (split_mn_size(mn, "cmp", sz)) alu_grp = 7;
    if (alu_grp >= 0) return emit_two_op_alu(alu_grp, sz, src, dst, out);

    if (split_mn_size(mn, "test", sz)) {
        if (sz == 0) {
            if (src.kind == OP_REG) sz = src.reg.size;
            else if (dst.kind == OP_REG) sz = dst.reg.size;
        }
        if (sz == 0) return false;
        if (src.kind == OP_REG && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
            if (sz == 2) out.emit8(0x66);
            emit_rex_for_rm(out, sz, src.reg.num, dst, sz == 1, src.reg.cls == RC_GPR);
            out.emit8(sz == 1 ? 0x84 : 0x85);
            return emit_modrm_rm(out, src.reg.num, dst);
        }
        if (src.kind == OP_IMM && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
            if (src.imm.kind != VK_ABS) return false;
            int imm_sz = (sz == 8) ? 4 : sz;
            if (sz == 2) out.emit8(0x66);
            emit_rex_for_rm(out, sz, 0, dst, sz == 1);
            if (dst.kind == OP_REG && dst.reg.num == 0 && dst.reg.cls == RC_GPR) {
                out.emit8(sz == 1 ? 0xA8 : 0xA9);
            } else {
                out.emit8(sz == 1 ? 0xF6 : 0xF7);
                if (!emit_modrm_rm(out, 0, dst, imm_sz)) return false;
            }
            if (imm_sz == 1) out.emit8((uint8_t)src.imm.val);
            else if (imm_sz == 2) out.emit16((uint16_t)src.imm.val);
            else out.emit32((uint32_t)src.imm.val);
            return true;
        }
        return false;
    }

    int sh_ext = -1;
    if (split_mn_size(mn, "shl", sz) || split_mn_size(mn, "sal", sz)) sh_ext = 4;
    else if (split_mn_size(mn, "shr", sz)) sh_ext = 5;
    else if (split_mn_size(mn, "sar", sz)) sh_ext = 7;
    if (sh_ext >= 0 && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
        if (sz == 0 && dst.kind == OP_REG) sz = dst.reg.size;
        if (sz == 0) return false;
        if (src.kind == OP_REG && src.reg.cls == RC_GPR && src.reg.size == 1 && src.reg.num == 1) {
            if (sz == 2) out.emit8(0x66);
            emit_rex_for_rm(out, sz, 0, dst, sz == 1);
            out.emit8(sz == 1 ? 0xD2 : 0xD3);
            return emit_modrm_rm(out, (uint8_t)sh_ext, dst);
        }
        if (src.kind == OP_IMM && src.imm.kind == VK_ABS) {
            if (sz == 2) out.emit8(0x66);
            emit_rex_for_rm(out, sz, 0, dst, sz == 1);
            if (src.imm.val == 1) {
                out.emit8(sz == 1 ? 0xD0 : 0xD1);
                return emit_modrm_rm(out, (uint8_t)sh_ext, dst);
            }
            out.emit8(sz == 1 ? 0xC0 : 0xC1);
            if (!emit_modrm_rm(out, (uint8_t)sh_ext, dst, 1)) return false;
            out.emit8((uint8_t)(src.imm.val & 0xFF));
            return true;
        }
        return false;
    }

    if (split_mn_size(mn, "xchg", sz)) {
        if (sz == 0) {
            if (src.kind == OP_REG) sz = src.reg.size;
            else if (dst.kind == OP_REG) sz = dst.reg.size;
        }
        if (sz == 0) return false;
        const AsmOperand* reg_op = (src.kind == OP_REG) ? &src : (dst.kind == OP_REG ? &dst : nullptr);
        const AsmOperand* rm_op  = (src.kind == OP_REG) ? &dst : &src;
        if (reg_op && (rm_op->kind == OP_REG || rm_op->kind == OP_MEM)) {
            if (sz == 2) out.emit8(0x66);
            emit_rex_for_rm(out, sz, reg_op->reg.num, *rm_op, sz == 1, reg_op->reg.cls == RC_GPR);
            out.emit8(sz == 1 ? 0x86 : 0x87);
            return emit_modrm_rm(out, reg_op->reg.num, *rm_op);
        }
        return false;
    }

    if ((split_mn_size(mn, "cmpxchg", sz) || split_mn_size(mn, "xadd", sz)) &&
        src.kind == OP_REG && (dst.kind == OP_REG || dst.kind == OP_MEM))
    {
        if (sz == 0) sz = src.reg.size;
        uint8_t op2 = (mn[0] == 'c') ? (sz == 1 ? 0xB0 : 0xB1) : (sz == 1 ? 0xC0 : 0xC1);
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, src.reg.num, dst, sz == 1, src.reg.cls == RC_GPR);
        out.emit8(0x0F); out.emit8(op2);
        return emit_modrm_rm(out, src.reg.num, dst);
    }

    bool is_bsf = split_mn_size(mn, "bsf", sz);
    bool is_bsr = !is_bsf && split_mn_size(mn, "bsr", sz);
    bool is_popcnt = !is_bsf && !is_bsr && split_mn_size(mn, "popcnt", sz);
    bool is_tzcnt  = !is_bsf && !is_bsr && !is_popcnt && split_mn_size(mn, "tzcnt", sz);
    bool is_lzcnt  = !is_bsf && !is_bsr && !is_popcnt && !is_tzcnt && split_mn_size(mn, "lzcnt", sz);
    if ((is_bsf || is_bsr || is_popcnt || is_tzcnt || is_lzcnt) &&
        (src.kind == OP_REG || src.kind == OP_MEM) && dst.kind == OP_REG)
    {
        if (sz == 0) sz = dst.reg.size;
        if (sz < 2) return false;
        if (is_popcnt || is_tzcnt || is_lzcnt) out.emit8(0xF3);
        if (sz == 2) out.emit8(0x66);
        emit_rex_for_rm(out, sz, dst.reg.num, src);
        out.emit8(0x0F);
        out.emit8(is_bsf ? 0xBC : is_bsr ? 0xBD : is_popcnt ? 0xB8 : is_tzcnt ? 0xBC : 0xBD);
        return emit_modrm_rm(out, dst.reg.num, src);
    }

    int bt_kind = -1;
    if (split_mn_size(mn, "bt", sz)) bt_kind = 0;
    else if (split_mn_size(mn, "bts", sz)) bt_kind = 1;
    else if (split_mn_size(mn, "btr", sz)) bt_kind = 2;
    else if (split_mn_size(mn, "btc", sz)) bt_kind = 3;
    if (bt_kind >= 0 && (dst.kind == OP_REG || dst.kind == OP_MEM)) {
        if (sz == 0 && dst.kind == OP_REG) sz = dst.reg.size;
        if (sz < 2) return false;
        if (src.kind == OP_REG) {
            static const uint8_t BT_OP[4] = {0xA3, 0xAB, 0xB3, 0xBB};
            if (sz == 2) out.emit8(0x66);
            emit_rex_for_rm(out, sz, src.reg.num, dst);
            out.emit8(0x0F); out.emit8(BT_OP[bt_kind]);
            return emit_modrm_rm(out, src.reg.num, dst);
        }
        if (src.kind == OP_IMM && src.imm.kind == VK_ABS) {
            if (sz == 2) out.emit8(0x66);
            emit_rex_for_rm(out, sz, 0, dst);
            out.emit8(0x0F); out.emit8(0xBA);
            if (!emit_modrm_rm(out, (uint8_t)(4 + bt_kind), dst, 1)) return false;
            out.emit8((uint8_t)(src.imm.val & 0xFF));
            return true;
        }
        return false;
    }

    if (mn == "lar" && (src.kind == OP_REG || src.kind == OP_MEM) && dst.kind == OP_REG && dst.reg.size >= 2) {
        if (dst.reg.size == 2) out.emit8(0x66);
        emit_rex_for_rm(out, dst.reg.size, dst.reg.num, src);
        out.emit8(0x0F); out.emit8(0x02);
        return emit_modrm_rm(out, dst.reg.num, src);
    }
    if (mn == "invpcid" && src.kind == OP_MEM && dst.kind == OP_REG && dst.reg.size == 8) {
        out.emit8(0x66);
        emit_rex_for_rm(out, 4, dst.reg.num, src);
        out.emit8(0x0F); out.emit8(0x38); out.emit8(0x82);
        return emit_modrm_rm(out, dst.reg.num, src);
    }
    if (src.kind == OP_REG && src.reg.cls == RC_ST && src.reg.num == 0 &&
        dst.kind == OP_REG && dst.reg.cls == RC_ST)
    {
        if (mn == "faddp")  { out.emit8(0xDE); out.emit8((uint8_t)(0xC0 + dst.reg.num)); return true; }
        if (mn == "fmulp")  { out.emit8(0xDE); out.emit8((uint8_t)(0xC8 + dst.reg.num)); return true; }
        if (mn == "fsubp")  { out.emit8(0xDE); out.emit8((uint8_t)(0xE0 + dst.reg.num)); return true; }
        if (mn == "fsubrp") { out.emit8(0xDE); out.emit8((uint8_t)(0xE8 + dst.reg.num)); return true; }
        if (mn == "fdivp")  { out.emit8(0xDE); out.emit8((uint8_t)(0xF0 + dst.reg.num)); return true; }
        if (mn == "fdivrp") { out.emit8(0xDE); out.emit8((uint8_t)(0xF8 + dst.reg.num)); return true; }
    }
    if (split_mn_size(mn, "out", sz) && src.kind == OP_REG && src.reg.num == 0) {
        if (sz == 0) sz = src.reg.size;
        if (sz == 2) out.emit8(0x66);
        if (dst.kind == OP_IMM && dst.imm.kind == VK_ABS && dst.imm.val >= 0 && dst.imm.val <= 255) {
            out.emit8(sz == 1 ? 0xE6 : 0xE7); out.emit8((uint8_t)dst.imm.val); return true;
        }
        if (dst.kind == OP_REG && dst.reg.num == 2 && dst.reg.size == 2) {
            out.emit8(sz == 1 ? 0xEE : 0xEF); return true;
        }
        return false;
    }
    if (split_mn_size(mn, "in", sz) && dst.kind == OP_REG && dst.reg.num == 0) {
        if (sz == 0) sz = dst.reg.size;
        if (sz == 2) out.emit8(0x66);
        if (src.kind == OP_IMM && src.imm.kind == VK_ABS && src.imm.val >= 0 && src.imm.val <= 255) {
            out.emit8(sz == 1 ? 0xE4 : 0xE5); out.emit8((uint8_t)src.imm.val); return true;
        }
        if (src.kind == OP_REG && src.reg.num == 2 && src.reg.size == 2) {
            out.emit8(sz == 1 ? 0xEC : 0xED); return true;
        }
        return false;
    }
    return false;
}

bool emit_insn(const AsmStmt& st, const ExprCtx& ctx, MiniAsOut& out) {
    if (st.mn == "extable_type_reg") return emit_extable_type_reg(st.ops, ctx, out);

    bool is_str16 = (st.ops.empty() && (st.mn == "movsw" || st.mn == "stosw" || st.mn == "insw" || st.mn == "outsw"));
    if (is_str16) out.emit8(0x66);
    if (st.prefixes & 1) out.emit8(0xF0);
    if (st.prefixes & 2) out.emit8(0xF3);
    if (st.prefixes & 4) out.emit8(0xF2);

    if (st.ops.empty()) return emit_zero_op_insn(st.mn, out);

    std::vector<std::string_view> op_svs;
    if (!split_operands(st.ops, op_svs) || op_svs.empty() || op_svs.size() > 3) return false;

    bool is_br = (st.mn == "jmp" || st.mn == "jmpq" || st.mn == "call" || st.mn == "callq" ||
                  (st.mn.size() >= 2 && st.mn[0] == 'j' && parse_cc_suffix(st.mn.substr(1)) >= 0));

    AsmOperand op[3];
    for (size_t i = 0; i < op_svs.size(); i++) {
        if (!parse_operand(op_svs[i], ctx, is_br && op_svs.size() == 1, op[i])) return false;
    }
    for (size_t i = 0; i < op_svs.size(); i++) {
        if (op[i].seg_override) { out.emit8(op[i].seg_override); break; }
    }

    if (is_br && op_svs.size() == 1) return emit_branch_or_call_insn(st.mn, op[0], out);
    if (op_svs.size() == 1)          return emit_unary_insn(st.mn, op[0], out);
    if (op_svs.size() == 2)          return emit_two_op_insn(st.mn, op[0], op[1], out);
    return false;
}

} // namespace
} // namespace detail

bool match_or_emit_inline_asm(
    std::string_view raw,
    bool emit,
    uint32_t cur_sec_idx,
    HostX64Enc* enc,
    MiniElfBuilder* elf,
    MiniFuncAsmCtx* fctx)
{
    (void)enc;
    using namespace detail;

    if (raw.empty()) return true;
    std::string scratch_cleaned;
    std::vector<AsmStmt> stmts;
    stmts.reserve(16);
    if (!parse_asm_statements(raw, scratch_cleaned, stmts)) return false;
    if (stmts.empty()) return true;

    std::vector<NumLabelLoc> nlabels;
    nlabels.reserve(16);
    std::vector<uint32_t> sec_stack;
    sec_stack.reserve(8);

    MiniAsOut dry;
    bool saw_skip = false;
    std::vector<uint32_t> prev_sizes;
    for (int pass = 0; pass < 3; pass++) {
        std::vector<NumLabelLoc> next_labels;
        next_labels.reserve(16);
        dry.init_dry(cur_sec_idx);
        if (emit && elf) {
            dry.dry_sizes.resize(elf->secs.size(), 0);
            dry.dry_names.resize(elf->secs.size(), std::string_view());
            dry.dry_flags.resize(elf->secs.size(), 0);
            dry.dry_aligns.resize(elf->secs.size(), 1);
            for (size_t s = 1; s < elf->secs.size(); s++) {
                dry.dry_sizes[s] = (uint32_t)elf->secs[s].data.size();
                dry.dry_names[s] = elf->secs[s].name;
                dry.dry_flags[s] = elf->secs[s].sh_flags;
                dry.dry_aligns[s] = elf->secs[s].sh_addralign;
            }
        }
        sec_stack.clear();
        sec_stack.push_back(cur_sec_idx);
        dry.cur_sec = cur_sec_idx;
        saw_skip = false;

        for (uint32_t si = 0; si < (uint32_t)stmts.size(); si++) {
            const AsmStmt& st = stmts[si];
            if (st.is_num_label) { next_labels.push_back({st.label_num, si, dry.cur_sec, dry.pos()}); continue; }
            if (st.is_str_label) continue;
            ExprCtx ectx{si, dry.cur_sec, dry.pos(), pass > 0, pass > 0 ? &nlabels : &next_labels, fctx};
            if (st.mn[0] == '.') {
                if (!emit_directive(st, ectx, dry, sec_stack, &saw_skip)) return false;
            } else {
                if (!emit_insn(st, ectx, dry)) return false;
            }
        }
        if (sec_stack.size() != 1) return false;
        nlabels = std::move(next_labels);
        if (pass == 0 && !saw_skip) {
            bool has_fwd = false;
            for (const auto& st : stmts) {
                if (!st.is_num_label && !st.is_str_label &&
                    (st.ops.find('f') != std::string_view::npos || st.ops.find('b') != std::string_view::npos)) {
                    has_fwd = true; break;
                }
            }
            if (!has_fwd) break;
        }
        if (pass > 0 && dry.dry_sizes == prev_sizes) break;
        prev_sizes = dry.dry_sizes;
    }

    if (!emit) return true;

    MiniAsOut real_out;
    real_out.emit = true;
    real_out.elf = elf;
    real_out.fctx = fctx;
    real_out.cur_sec = cur_sec_idx;
    sec_stack.clear();
    sec_stack.push_back(cur_sec_idx);

    for (uint32_t si = 0; si < (uint32_t)stmts.size(); si++) {
        const AsmStmt& st = stmts[si];
        if (st.is_num_label) continue;
        if (st.is_str_label) {
            if (!st.label_str.empty() && st.label_str[0] == '.') {
                if (fctx) fctx->define_clabel(std::string(st.label_str), real_out.cur_sec, real_out.pos());
            } else if (!st.label_str.empty()) {
                elf->define_label_sym(st.label_str, real_out.cur_sec, real_out.pos());
            }
            continue;
        }
        ExprCtx ectx{si, real_out.cur_sec, real_out.pos(), true, &nlabels, fctx};
        if (st.mn[0] == '.') {
            if (!emit_directive(st, ectx, real_out, sec_stack)) return false;
        } else {
            if (!emit_insn(st, ectx, real_out)) return false;
        }
    }
    return sec_stack.size() == 1;
}

} // namespace host_mini_asm
