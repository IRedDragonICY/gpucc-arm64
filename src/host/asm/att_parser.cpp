#include "host/asm/att_parser.hpp"
#include "core/elf_format.hpp"

namespace host_mini_asm::detail {

using namespace elf64;

void MiniAsOut::init_dry(uint32_t root_sec_idx) {
    emit = false;
    dry_sizes.assign(root_sec_idx + 1, 0);
    dry_names.assign(root_sec_idx + 1, std::string_view());
    dry_flags.assign(root_sec_idx + 1, SHF_ALLOC | SHF_EXECINSTR);
    dry_aligns.assign(root_sec_idx + 1, 16);
    cur_sec = root_sec_idx;
}

uint32_t MiniAsOut::get_or_add_sec(std::string_view name, uint64_t flags, uint64_t align) {
    if (emit) return elf->get_or_add_sec(name, flags, align);
    for (uint32_t i = 1; i < (uint32_t)dry_names.size(); i++) {
        if (dry_names[i] == name) {
            dry_flags[i] |= flags;
            if (align > dry_aligns[i]) dry_aligns[i] = align;
            return i;
        }
    }
    uint32_t idx = (uint32_t)dry_sizes.size();
    dry_sizes.push_back(0);
    dry_names.push_back(name);
    dry_flags.push_back(flags);
    dry_aligns.push_back(align ? align : 1);
    return idx;
}

void MiniAsOut::set_align(uint64_t al) {
    if (emit) { if (al > elf->secs[cur_sec].sh_addralign) elf->secs[cur_sec].sh_addralign = al; }
    else      { if (al > dry_aligns[cur_sec]) dry_aligns[cur_sec] = al; }
}

void MiniAsOut::emit_fill(size_t n, uint8_t fill) {
    if (n == 0) return;
    if (emit) {
        auto& d = elf->secs[cur_sec].data;
        d.insert(d.end(), n, fill);
    } else {
        dry_sizes[cur_sec] += (uint32_t)n;
    }
}

void MiniAsOut::add_reloc_sec(uint64_t off, uint32_t target_sec, uint32_t rtype, int64_t addend) {
    if (emit) elf->secs[cur_sec].relocs.push_back({off, -(int32_t)target_sec - 1, rtype, addend});
}

void MiniAsOut::add_reloc_sym(uint64_t off, std::string_view sym, uint32_t rtype, int64_t addend) {
    if (emit) {
        int32_t sid = elf->intern_sym(sym);
        elf->secs[cur_sec].relocs.push_back({off, sid, rtype, addend});
    }
}

void MiniAsOut::add_clbl_fixup(uint32_t off, std::string_view lbl, int64_t addend, uint32_t rtype) {
    if (emit && fctx) fctx->fixups.push_back({cur_sec, off, std::string(lbl), addend, rtype});
}

bool split_operands(std::string_view ops, std::vector<std::string_view>& out) {
    out.clear();
    ops = trim_sv(ops);
    if (ops.empty()) return true;
    int depth = 0;
    bool in_q = false;
    size_t st = 0;
    for (size_t i = 0; i < ops.size(); i++) {
        char c = ops[i];
        if (c == '"') in_q = !in_q;
        else if (!in_q) {
            if (c == '(') depth++;
            else if (c == ')') { if (--depth < 0) return false; }
            else if (c == ',' && depth == 0) {
                out.push_back(trim_sv(ops.substr(st, i - st)));
                st = i + 1;
            }
        }
    }
    if (depth != 0 || in_q) return false;
    out.push_back(trim_sv(ops.substr(st)));
    return true;
}

bool parse_operand(std::string_view sv, const ExprCtx& ctx, bool is_branch_mn, AsmOperand& out) {
    out = {};
    sv = trim_sv(sv);
    if (sv.empty()) return false;
    if (sv[0] == '*') {
        out.is_indirect = true;
        sv = trim_sv(sv.substr(1));
        if (sv.empty()) return false;
    }
    if (sv[0] == '$') {
        out.kind = OP_IMM;
        return eval_expr(sv.substr(1), ctx, out.imm);
    }
    if (sv.size() > 4 && sv[0] == '%' && sv[3] == ':') {
        if (sv.substr(0, 4) == "%gs:") { out.seg_override = 0x65; sv = trim_sv(sv.substr(4)); }
        else if (sv.substr(0, 4) == "%fs:") { out.seg_override = 0x64; sv = trim_sv(sv.substr(4)); }
        else return false;
    }
    if (out.seg_override == 0 && !sv.empty() && sv[0] == '%') {
        RegInfo ri = parse_reg(sv);
        if (ri.cls != RC_NONE && ri.cls != RC_RIP) {
            out.kind = OP_REG;
            out.reg = ri;
            return true;
        }
        if (sv.find('(') == std::string_view::npos) return false;
    }
    if (is_branch_mn && !out.is_indirect && out.seg_override == 0 && sv.find('(') == std::string_view::npos) {
        out.kind = OP_BRANCH;
        return eval_expr(sv, ctx, out.imm);
    }
    auto lp = sv.find('(');
    if (lp != std::string_view::npos) {
        if (sv.back() != ')') return false;
        auto disp_sv = trim_sv(sv.substr(0, lp));
        auto inner = trim_sv(sv.substr(lp + 1, sv.size() - lp - 2));
        out.kind = OP_MEM;
        if (!disp_sv.empty()) {
            if (!eval_expr(disp_sv, ctx, out.imm)) return false;
            out.has_disp = true;
        }
        std::vector<std::string_view> parts;
        if (!split_operands(inner, parts) || parts.empty() || parts.size() > 3) return false;
        if (!parts[0].empty()) {
            RegInfo br = parse_reg(parts[0]);
            if (br.cls == RC_RIP) {
                if (parts.size() > 1) return false;
                out.is_rip = true;
                return true;
            }
            if (br.cls != RC_GPR || br.size != 8) return false;
            out.base = (int8_t)br.num;
        }
        if (parts.size() >= 2 && !parts[1].empty()) {
            RegInfo ir = parse_reg(parts[1]);
            if (ir.cls != RC_GPR || ir.size != 8 || ir.num == 4) return false;
            out.index = (int8_t)ir.num;
        }
        if (parts.size() == 3 && !parts[2].empty()) {
            AsmVal scv;
            if (!eval_expr(parts[2], ctx, scv) || scv.kind != VK_ABS) return false;
            if (scv.val != 1 && scv.val != 2 && scv.val != 4 && scv.val != 8) return false;
            out.scale = (uint8_t)scv.val;
        }
        return (out.base >= 0 || out.index >= 0 || out.has_disp);
    }
    out.kind = OP_MEM;
    out.is_abs_mem = true;
    out.has_disp = true;
    return eval_expr(sv, ctx, out.imm);
}

bool emit_modrm_rm(MiniAsOut& out, uint8_t reg_field, const AsmOperand& rm, int imm_after) {
    if (rm.kind == OP_REG) {
        out.modrm(3, reg_field, rm.reg.num);
        return true;
    }
    if (rm.kind != OP_MEM) return false;
    if (rm.is_rip) {
        out.modrm(0, reg_field, 5);
        uint32_t roff = out.pos();
        if (!rm.has_disp || rm.imm.kind == VK_ABS) {
            out.emit32((uint32_t)(int32_t)(rm.has_disp ? rm.imm.val : 0));
        } else if (rm.imm.kind == VK_SYM_OFF) {
            out.add_reloc_sym(roff, rm.imm.sym, R_X86_64_PC32, rm.imm.val - 4 - imm_after);
            out.emit32(0);
        } else if (rm.imm.kind == VK_SEC_OFF) {
            if (rm.imm.sec_idx == out.cur_sec) {
                int64_t rel = rm.imm.val - (int64_t)(roff + 4 + imm_after);
                out.emit32((uint32_t)(int32_t)rel);
            } else {
                out.add_reloc_sec(roff, rm.imm.sec_idx, R_X86_64_PC32, rm.imm.val - 4 - imm_after);
                out.emit32(0);
            }
        } else if (rm.imm.kind == VK_CLBL_OFF) {
            out.add_clbl_fixup(roff, rm.imm.sym, rm.imm.val - 4 - imm_after, R_X86_64_PC32);
            out.emit32(0);
        } else return false;
        return true;
    }
    if (rm.is_abs_mem) {
        out.modrm(0, reg_field, 4);
        out.sib(0, 4, 5);
        uint32_t roff = out.pos();
        if (rm.imm.kind == VK_ABS) {
            out.emit32((uint32_t)(int32_t)rm.imm.val);
        } else if (rm.imm.kind == VK_SYM_OFF) {
            out.add_reloc_sym(roff, rm.imm.sym, R_X86_64_32S, rm.imm.val);
            out.emit32(0);
        } else if (rm.imm.kind == VK_SEC_OFF) {
            out.add_reloc_sec(roff, rm.imm.sec_idx, R_X86_64_32S, rm.imm.val);
            out.emit32(0);
        } else return false;
        return true;
    }
    bool sym_disp = (rm.has_disp && rm.imm.kind != VK_ABS);
    int64_t disp = (rm.has_disp && rm.imm.kind == VK_ABS) ? rm.imm.val : 0;
    if (!sym_disp && (disp < -2147483648LL || disp > 2147483647LL)) return false;

    uint8_t sc_bits = (rm.scale == 8) ? 3 : (rm.scale == 4) ? 2 : (rm.scale == 2) ? 1 : 0;
    if (rm.base < 0) {
        if (rm.index < 0) return false;
        out.modrm(0, reg_field, 4);
        out.sib(sc_bits, (uint8_t)rm.index, 5);
        uint32_t roff = out.pos();
        if (sym_disp && rm.imm.kind == VK_SYM_OFF) { out.add_reloc_sym(roff, rm.imm.sym, R_X86_64_32S, rm.imm.val); out.emit32(0); }
        else if (!sym_disp) out.emit32((uint32_t)(int32_t)disp);
        else return false;
        return true;
    }

    uint8_t b = (uint8_t)rm.base;
    uint8_t b3 = b & 7;
    bool need_sib = (rm.index >= 0 || b3 == 4);
    uint8_t mod;
    if (!sym_disp && disp == 0 && b3 != 5) mod = 0;
    else if (!sym_disp && disp >= -128 && disp <= 127) mod = 1;
    else mod = 2;

    if (need_sib) {
        out.modrm(mod, reg_field, 4);
        out.sib(sc_bits, rm.index >= 0 ? (uint8_t)rm.index : 4, b);
    } else {
        out.modrm(mod, reg_field, b);
    }
    if (mod == 1) out.emit8((uint8_t)(int8_t)disp);
    else if (mod == 2) {
        uint32_t roff = out.pos();
        if (sym_disp && rm.imm.kind == VK_SYM_OFF) { out.add_reloc_sym(roff, rm.imm.sym, R_X86_64_32S, rm.imm.val); out.emit32(0); }
        else if (!sym_disp) out.emit32((uint32_t)(int32_t)disp);
        else return false;
    }
    return true;
}

void emit_rex_for_rm(MiniAsOut& out, uint8_t sz, uint8_t reg_field, const AsmOperand& rm,
                     bool force_if_byte_reg, bool is_reg_byte) {
    uint8_t x = (rm.kind == OP_MEM && rm.index >= 0) ? (uint8_t)rm.index : 0;
    uint8_t b = (rm.kind == OP_REG) ? rm.reg.num : ((rm.kind == OP_MEM && rm.base >= 0) ? (uint8_t)rm.base : 0);
    bool force = false;
    if (force_if_byte_reg) {
        if (is_reg_byte && reg_field >= 4) force = true;
        if (rm.kind == OP_REG && rm.reg.size == 1 && rm.reg.cls == RC_GPR && rm.reg.num >= 4) force = true;
    }
    out.rex(sz == 8, reg_field, x, b, force);
}

bool has_hi8_conflict(const AsmOperand& a, const AsmOperand& b) {
    bool a_hi = (a.kind == OP_REG && a.reg.cls == RC_GPR_HI8);
    bool b_hi = (b.kind == OP_REG && b.reg.cls == RC_GPR_HI8);
    if (!a_hi && !b_hi) return false;
    auto needs_rex = [](const AsmOperand& op) {
        if (op.kind == OP_REG) return op.reg.num >= 8 || (op.reg.cls == RC_GPR && op.reg.size == 1 && op.reg.num >= 4);
        if (op.kind == OP_MEM) return op.base >= 8 || op.index >= 8;
        return false;
    };
    return needs_rex(a) || needs_rex(b);
}

bool parse_asm_statements(std::string_view raw, std::string& scratch_cleaned, std::vector<AsmStmt>& stmts) {
    stmts.clear();
    if (raw.find('\0') != std::string_view::npos) return false;
    std::string_view src = raw;
    if (raw.find("/*") != std::string_view::npos) {
        scratch_cleaned.clear();
        scratch_cleaned.reserve(raw.size());
        bool in_q = false;
        for (size_t i = 0; i < raw.size(); ) {
            if (!in_q && i + 1 < raw.size() && raw[i] == '/' && raw[i + 1] == '*') {
                i += 2;
                while (i + 1 < raw.size() && !(raw[i] == '*' && raw[i + 1] == '/')) i++;
                if (i + 1 >= raw.size()) return false;
                i += 2;
                scratch_cleaned.push_back(' ');
                continue;
            }
            if (raw[i] == '"') in_q = !in_q;
            scratch_cleaned.push_back(raw[i++]);
        }
        src = scratch_cleaned;
    }

    bool in_extable_macro = false;
    uint8_t pending_pfx = 0;
    size_t pos = 0;
    while (pos < src.size()) {
        size_t nl = src.find('\n', pos);
        std::string_view line = (nl == std::string_view::npos) ? src.substr(pos) : src.substr(pos, nl - pos);
        pos = (nl == std::string_view::npos) ? src.size() : nl + 1;

        bool q = false;
        for (size_t i = 0; i < line.size(); i++) {
            if (line[i] == '"') q = !q;
            else if (!q && line[i] == '#') { line = line.substr(0, i); break; }
        }
        line = trim_sv(line);
        if (line.empty()) continue;

        if (in_extable_macro) {
            if (line == ".endm") in_extable_macro = false;
            continue;
        }
        if (line.rfind(".macro ", 0) == 0 || line.rfind(".macro\t", 0) == 0) {
            auto rest = trim_sv(line.substr(6));
            if (rest.rfind("extable_type_reg", 0) == 0) { in_extable_macro = true; continue; }
            return false;
        }

        size_t sp = 0;
        while (sp < line.size()) {
            bool iq = false;
            size_t sc = sp;
            while (sc < line.size()) {
                if (line[sc] == '"') iq = !iq;
                else if (!iq && line[sc] == ';') break;
                sc++;
            }
            std::string_view part = trim_sv(line.substr(sp, sc - sp));
            sp = (sc < line.size()) ? sc + 1 : line.size();
            if (part.empty()) continue;

            while (!part.empty()) {
                if (part[0] == '%') break;
                size_t col = std::string_view::npos;
                for (size_t k = 0; k < part.size(); k++) {
                    char c = part[k];
                    if (c == ':') { col = k; break; }
                    if (c == ' ' || c == '\t' || c == '"' || c == ',' || c == '(') break;
                }
                if (col == std::string_view::npos || col == 0) break;
                std::string_view lbl = part.substr(0, col);
                bool all_digits = true;
                uint32_t lnum = 0;
                for (char c : lbl) {
                    if (c < '0' || c > '9') { all_digits = false; break; }
                    lnum = lnum * 10u + (uint32_t)(c - '0');
                }
                AsmStmt ls;
                if (all_digits) {
                    ls.is_num_label = true;
                    ls.label_num = lnum;
                } else {
                    if (lbl.empty() || !is_ident_start(lbl[0])) return false;
                    for (char c : lbl) if (!is_ident_char(c)) return false;
                    ls.is_str_label = true;
                    ls.label_str = lbl;
                }
                stmts.push_back(ls);
                part = trim_sv(part.substr(col + 1));
            }
            if (part.empty()) continue;

            while (!part.empty()) {
                size_t ws = 0;
                while (ws < part.size() && part[ws] != ' ' && part[ws] != '\t') ws++;
                std::string_view tok = part.substr(0, ws);
                uint8_t pbit = 0;
                if (tok == "lock") pbit = 1;
                else if (tok == "rep" || tok == "repz" || tok == "repe") pbit = 2;
                else if (tok == "repne" || tok == "repnz") pbit = 4;
                if (!pbit) break;
                pending_pfx |= pbit;
                part = trim_sv(part.substr(ws));
            }
            if (part.empty()) continue;

            size_t ws = 0;
            while (ws < part.size() && part[ws] != ' ' && part[ws] != '\t') ws++;
            AsmStmt st;
            st.prefixes = pending_pfx;
            pending_pfx = 0;
            st.mn = part.substr(0, ws);
            st.ops = trim_sv(part.substr(ws));
            stmts.push_back(st);
        }
    }
    return !in_extable_macro && pending_pfx == 0;
}

int parse_cc_suffix(std::string_view cc) {
    if (cc == "o") return 0x0;
    if (cc == "no") return 0x1;
    if (cc == "b" || cc == "c" || cc == "nae") return 0x2;
    if (cc == "ae" || cc == "nb" || cc == "nc") return 0x3;
    if (cc == "e" || cc == "z") return 0x4;
    if (cc == "ne" || cc == "nz") return 0x5;
    if (cc == "be" || cc == "na") return 0x6;
    if (cc == "a" || cc == "nbe") return 0x7;
    if (cc == "s") return 0x8;
    if (cc == "ns") return 0x9;
    if (cc == "p" || cc == "pe") return 0xA;
    if (cc == "np" || cc == "po") return 0xB;
    if (cc == "l" || cc == "nge") return 0xC;
    if (cc == "ge" || cc == "nl") return 0xD;
    if (cc == "le" || cc == "ng") return 0xE;
    if (cc == "g" || cc == "nle") return 0xF;
    return -1;
}

bool split_mn_size(std::string_view mn, std::string_view base, uint8_t& out_sz) {
    if (mn == base) { out_sz = 0; return true; }
    if (mn.size() == base.size() + 1 && mn.substr(0, base.size()) == base) {
        char sfx = mn.back();
        if (sfx == 'b') { out_sz = 1; return true; }
        if (sfx == 'w') { out_sz = 2; return true; }
        if (sfx == 'l') { out_sz = 4; return true; }
        if (sfx == 'q') { out_sz = 8; return true; }
    }
    return false;
}

bool emit_directive(
    const AsmStmt& st, const ExprCtx& ctx, MiniAsOut& out,
    std::vector<uint32_t>& sec_stack, bool* out_saw_skip)
{
    std::string_view mn = st.mn;
    std::string_view ops = st.ops;

    if (mn == ".purgem") return trim_sv(ops) == "extable_type_reg";
    if (mn == ".popsection") {
        if (sec_stack.size() <= 1) return false;
        sec_stack.pop_back();
        out.cur_sec = sec_stack.back();
        return true;
    }
    if (mn == ".pushsection") {
        std::vector<std::string_view> parts;
        if (!split_operands(ops, parts) || parts.empty()) return false;
        std::string_view name = parts[0];
        if (name.size() >= 2 && name.front() == '"' && name.back() == '"')
            name = name.substr(1, name.size() - 2);
        if (name.empty()) return false;
        uint64_t flags = 0;
        if (parts.size() >= 2) {
            std::string_view fs = parts[1];
            if (fs.size() >= 2 && fs.front() == '"' && fs.back() == '"')
                fs = fs.substr(1, fs.size() - 2);
            for (char c : fs) {
                if (c == 'a') flags |= SHF_ALLOC;
                else if (c == 'w') flags |= SHF_WRITE;
                else if (c == 'x') flags |= SHF_EXECINSTR;
                else return false;
            }
        }
        uint32_t sidx = out.get_or_add_sec(name, flags, 1);
        sec_stack.push_back(sidx);
        out.cur_sec = sidx;
        return true;
    }
    if (mn == ".balign" || mn == ".align" || mn == ".p2align") {
        std::vector<std::string_view> parts;
        if (!split_operands(ops, parts) || parts.empty() || parts.size() > 2) return false;
        AsmVal av;
        if (!eval_expr(parts[0], ctx, av) || av.kind != VK_ABS || av.val < 0) return false;
        uint64_t al = (mn == ".p2align") ? (1ULL << (uint64_t)av.val) : (uint64_t)av.val;
        if (al == 0) al = 1;
        if ((al & (al - 1)) != 0) return false;
        uint8_t fill = (out.cur_flags() & SHF_EXECINSTR) ? 0x90 : 0x00;
        if (parts.size() == 2) {
            AsmVal fv;
            if (!eval_expr(parts[1], ctx, fv) || fv.kind != VK_ABS) return false;
            fill = (uint8_t)(fv.val & 0xFF);
        }
        out.set_align(al);
        uint32_t rem = out.pos() & (uint32_t)(al - 1);
        if (rem) out.emit_fill((size_t)(al - rem), fill);
        return true;
    }
    if (mn == ".org") {
        AsmVal v;
        if (!eval_expr(ops, ctx, v)) return false;
        if (v.unresolved) return true;
        uint32_t target = 0;
        if (v.kind == VK_SEC_OFF && v.sec_idx == out.cur_sec && v.val >= 0) target = (uint32_t)v.val;
        else if (v.kind == VK_ABS && v.val >= 0) target = (uint32_t)v.val;
        else return false;
        uint32_t cur = out.pos();
        if (target < cur) return false;
        out.emit_fill(target - cur, 0);
        return true;
    }
    if (mn == ".skip" || mn == ".space") {
        if (out_saw_skip) *out_saw_skip = true;
        std::vector<std::string_view> parts;
        if (!split_operands(ops, parts) || parts.empty() || parts.size() > 2) return false;
        AsmVal cnt;
        if (!eval_expr(parts[0], ctx, cnt)) return false;
        uint8_t fill = 0;
        if (parts.size() == 2) {
            AsmVal fv;
            if (!eval_expr(parts[1], ctx, fv) || fv.kind != VK_ABS) return false;
            fill = (uint8_t)(fv.val & 0xFF);
        }
        if (cnt.unresolved) return true;
        if (cnt.kind != VK_ABS || cnt.val < 0 || cnt.val > 4096) return false;
        out.emit_fill((size_t)cnt.val, fill);
        return true;
    }
    if (mn == ".byte" || mn == ".word" || mn == ".2byte" || mn == ".short" ||
        mn == ".long" || mn == ".4byte" || mn == ".quad" || mn == ".8byte")
    {
        int width = (mn == ".byte") ? 1 : (mn == ".word" || mn == ".2byte" || mn == ".short") ? 2 :
                    (mn == ".long" || mn == ".4byte") ? 4 : 8;
        std::vector<std::string_view> parts;
        if (!split_operands(ops, parts) || parts.empty()) return false;
        for (auto sv : parts) {
            ExprCtx ectx = ctx;
            ectx.cur_off = out.pos();
            AsmVal v;
            if (!eval_expr(sv, ectx, v)) {
                auto tsv = trim_sv(sv);
                if (tsv.size() >= 3 && tsv[0] == '%' && parse_reg(tsv).cls != RC_NONE) {
                    v.kind = VK_ABS;
                    v.val = 0;
                } else {
                    return false;
                }
            }
            uint32_t roff = out.pos();
            if (v.kind == VK_ABS) {
                if (width == 1) out.emit8((uint8_t)(v.val & 0xFF));
                else if (width == 2) out.emit16((uint16_t)(v.val & 0xFFFF));
                else if (width == 4) out.emit32((uint32_t)(v.val & 0xFFFFFFFFULL));
                else out.emit64((uint64_t)v.val);
            } else if (width == 4 && v.kind == VK_PCREL_SEC) {
                out.add_reloc_sec(roff, v.sec_idx, R_X86_64_PC32, v.val); out.emit32(0);
            } else if (width == 4 && v.kind == VK_PCREL_SYM) {
                out.add_reloc_sym(roff, v.sym, R_X86_64_PC32, v.val); out.emit32(0);
            } else if (width == 4 && v.kind == VK_PCREL_CLBL) {
                out.add_clbl_fixup(roff, v.sym, v.val, R_X86_64_PC32); out.emit32(0);
            } else if (width == 4 && v.kind == VK_SEC_OFF) {
                out.add_reloc_sec(roff, v.sec_idx, R_X86_64_32, v.val); out.emit32(0);
            } else if (width == 4 && v.kind == VK_SYM_OFF) {
                out.add_reloc_sym(roff, v.sym, R_X86_64_32, v.val); out.emit32(0);
            } else if (width == 8 && v.kind == VK_SEC_OFF) {
                out.add_reloc_sec(roff, v.sec_idx, R_X86_64_64, v.val); out.emit64(0);
            } else if (width == 8 && v.kind == VK_SYM_OFF) {
                out.add_reloc_sym(roff, v.sym, R_X86_64_64, v.val); out.emit64(0);
            } else {
                return false;
            }
        }
        return true;
    }
    return false;
}

} // namespace host_mini_asm::detail
