#pragma once
// Included by backend/codegen/func_compiler.cuh (out-of-class template members)


// Standalone __forceinline__ helpers for GNU extended inline assembly

__device__ __forceinline__ uint8_t fc_parse_asm_cc_str(const char* s, uint32_t l) {
    if (dev_streq_cstr(s, l, "e") || dev_streq_cstr(s, l, "z")) return CC_E;
    if (dev_streq_cstr(s, l, "ne") || dev_streq_cstr(s, l, "nz")) return CC_NE;
    if (dev_streq_cstr(s, l, "c") || dev_streq_cstr(s, l, "b") || dev_streq_cstr(s, l, "nae")) return CC_B;
    if (dev_streq_cstr(s, l, "nc") || dev_streq_cstr(s, l, "nb") || dev_streq_cstr(s, l, "ae")) return CC_AE;
    if (dev_streq_cstr(s, l, "a") || dev_streq_cstr(s, l, "nbe")) return CC_A;
    if (dev_streq_cstr(s, l, "be") || dev_streq_cstr(s, l, "na")) return CC_BE;
    if (dev_streq_cstr(s, l, "s")) return CC_S;
    if (dev_streq_cstr(s, l, "ns")) return CC_NS;
    if (dev_streq_cstr(s, l, "o")) return CC_O;
    if (dev_streq_cstr(s, l, "no")) return CC_NO;
    if (dev_streq_cstr(s, l, "p") || dev_streq_cstr(s, l, "pe")) return CC_P;
    if (dev_streq_cstr(s, l, "np") || dev_streq_cstr(s, l, "po")) return CC_NP;
    if (dev_streq_cstr(s, l, "l") || dev_streq_cstr(s, l, "nge")) return CC_L;
    if (dev_streq_cstr(s, l, "ge") || dev_streq_cstr(s, l, "nl")) return CC_GE;
    if (dev_streq_cstr(s, l, "le") || dev_streq_cstr(s, l, "ng")) return CC_LE;
    if (dev_streq_cstr(s, l, "g") || dev_streq_cstr(s, l, "nle")) return CC_G;
    return CC_E;
}

__device__ __forceinline__ uint32_t fc_asm_clobber_reg_mask(const char* r, uint32_t rl) {
    if (dev_streq_cstr(r, rl, "rax") || dev_streq_cstr(r, rl, "eax") || dev_streq_cstr(r, rl, "ax") || dev_streq_cstr(r, rl, "al")) return 1u << RAX;
    if (dev_streq_cstr(r, rl, "rcx") || dev_streq_cstr(r, rl, "ecx") || dev_streq_cstr(r, rl, "cx") || dev_streq_cstr(r, rl, "cl")) return 1u << RCX;
    if (dev_streq_cstr(r, rl, "rdx") || dev_streq_cstr(r, rl, "edx") || dev_streq_cstr(r, rl, "dx") || dev_streq_cstr(r, rl, "dl")) return 1u << RDX;
    if (dev_streq_cstr(r, rl, "rbx") || dev_streq_cstr(r, rl, "ebx") || dev_streq_cstr(r, rl, "bx") || dev_streq_cstr(r, rl, "bl")) return 1u << RBX;
    if (dev_streq_cstr(r, rl, "rsi") || dev_streq_cstr(r, rl, "esi") || dev_streq_cstr(r, rl, "si")) return 1u << RSI;
    if (dev_streq_cstr(r, rl, "rdi") || dev_streq_cstr(r, rl, "edi") || dev_streq_cstr(r, rl, "di")) return 1u << RDI;
    if (dev_streq_cstr(r, rl, "r8") || dev_streq_cstr(r, rl, "r8d")) return 1u << R8;
    if (dev_streq_cstr(r, rl, "r9") || dev_streq_cstr(r, rl, "r9d")) return 1u << R9;
    if (dev_streq_cstr(r, rl, "r10") || dev_streq_cstr(r, rl, "r10d")) return 1u << R10;
    if (dev_streq_cstr(r, rl, "r11") || dev_streq_cstr(r, rl, "r11d")) return 1u << R11;
    if (dev_streq_cstr(r, rl, "r12") || dev_streq_cstr(r, rl, "r12d")) return 1u << R12;
    if (dev_streq_cstr(r, rl, "r13") || dev_streq_cstr(r, rl, "r13d")) return 1u << R13;
    if (dev_streq_cstr(r, rl, "r14") || dev_streq_cstr(r, rl, "r14d")) return 1u << R14;
    if (dev_streq_cstr(r, rl, "r15") || dev_streq_cstr(r, rl, "r15d")) return 1u << R15;
    return 0u;
}

// Tier-1 On-GPU Inline-ASM Encoder: encodes common 1-instruction kernel inline asm
// directly into IR_RAW_BYTES with ZERO GAS! Complex/directive/label asm falls through cleanly to Mini-GAS!
__device__ __forceinline__ bool fc_try_encode_simple_asm(
    const char* s, uint32_t len, uint8_t out[16], uint8_t& olen)
{
    olen = 0;
    uint32_t p = 0;
    auto skip_ws_cmt = [&]() {
        while (p < len) {
            if (s[p] == ' ' || s[p] == '\t' || s[p] == '\n' || s[p] == '\r' || s[p] == ';') { p++; continue; }
            if (p + 1 < len && s[p] == '/' && s[p + 1] == '*') {
                p += 2;
                while (p + 1 < len && !(s[p] == '*' && s[p + 1] == '/')) p++;
                if (p + 1 < len) p += 2; else p = len;
                continue;
            }
            break;
        }
    };
    auto parse_reg = [&](uint8_t& reg, uint8_t& sz) -> bool {
        while (p < len && (s[p] == ' ' || s[p] == '\t')) p++;
        if (p >= len || s[p] != '%') return false;
        p++;
        uint32_t rs = p;
        while (p < len && ((s[p] >= 'a' && s[p] <= 'z') || (s[p] >= '0' && s[p] <= '9'))) p++;
        uint32_t rl = p - rs;
        const char* r = s + rs;
        // 64-bit
        if (rl == 3 && r[0] == 'r') {
            if (r[1]=='a'&&r[2]=='x') { reg=0; sz=8; return true; }
            if (r[1]=='c'&&r[2]=='x') { reg=1; sz=8; return true; }
            if (r[1]=='d'&&r[2]=='x') { reg=2; sz=8; return true; }
            if (r[1]=='b'&&r[2]=='x') { reg=3; sz=8; return true; }
            if (r[1]=='s'&&r[2]=='p') { reg=4; sz=8; return true; }
            if (r[1]=='b'&&r[2]=='p') { reg=5; sz=8; return true; }
            if (r[1]=='s'&&r[2]=='i') { reg=6; sz=8; return true; }
            if (r[1]=='d'&&r[2]=='i') { reg=7; sz=8; return true; }
            if (r[1]=='1'&&r[2]>='0'&&r[2]<='5') { reg=10+(r[2]-'0'); sz=8; return true; }
        }
        if (rl == 2 && r[0] == 'r' && r[1] >= '8' && r[1] <= '9') { reg = (uint8_t)(r[1]-'0'); sz=8; return true; }
        // 32-bit
        if (rl == 3 && r[0] == 'e') {
            if (r[1]=='a'&&r[2]=='x') { reg=0; sz=4; return true; }
            if (r[1]=='c'&&r[2]=='x') { reg=1; sz=4; return true; }
            if (r[1]=='d'&&r[2]=='x') { reg=2; sz=4; return true; }
            if (r[1]=='b'&&r[2]=='x') { reg=3; sz=4; return true; }
            if (r[1]=='s'&&r[2]=='p') { reg=4; sz=4; return true; }
            if (r[1]=='b'&&r[2]=='p') { reg=5; sz=4; return true; }
            if (r[1]=='s'&&r[2]=='i') { reg=6; sz=4; return true; }
            if (r[1]=='d'&&r[2]=='i') { reg=7; sz=4; return true; }
        }
        if (rl == 3 && r[0] == 'r' && r[1] >= '8' && r[1] <= '9' && r[2] == 'd') { reg=(uint8_t)(r[1]-'0'); sz=4; return true; }
        if (rl == 4 && r[0] == 'r' && r[1] == '1' && r[2] >= '0' && r[2] <= '5' && r[3] == 'd') { reg=10+(r[2]-'0'); sz=4; return true; }
        // 16-bit & 8-bit (for in/out)
        if (rl == 2) {
            if (r[0]=='a'&&r[1]=='l') { reg=0; sz=1; return true; }
            if (r[0]=='a'&&r[1]=='x') { reg=0; sz=2; return true; }
            if (r[0]=='d'&&r[1]=='x') { reg=2; sz=2; return true; }
        }
        return false;
    };
    auto parse_mem_ind = [&](uint8_t& base) -> bool {
        while (p < len && (s[p] == ' ' || s[p] == '\t')) p++;
        if (p >= len || s[p] != '(') return false;
        p++;
        uint8_t sz = 0;
        if (!parse_reg(base, sz) || sz != 8) return false;
        while (p < len && (s[p] == ' ' || s[p] == '\t')) p++;
        if (p >= len || s[p] != ')') return false;
        p++;
        return true;
    };
    auto emit_rex = [&](bool w, uint8_t reg, uint8_t rm) {
        uint8_t v = 0x40 | (w ? 8 : 0) | ((reg >> 3) ? 4 : 0) | ((rm >> 3) ? 1 : 0);
        if (v != 0x40) out[olen++] = v;
    };
    auto emit_modrm_ind = [&](uint8_t reg_f, uint8_t base) {
        uint8_t b3 = base & 7;
        if (b3 == 5) { // %rbp/%r13 needs disp8=0
            out[olen++] = (uint8_t)((1 << 6) | ((reg_f & 7) << 3) | 5);
            out[olen++] = 0;
        } else if (b3 == 4) { // %rsp/%r12 needs SIB
            out[olen++] = (uint8_t)(((reg_f & 7) << 3) | 4);
            out[olen++] = 0x24;
        } else {
            out[olen++] = (uint8_t)(((reg_f & 7) << 3) | b3);
        }
    };
    auto check_end = [&]() -> bool { skip_ws_cmt(); return p == len; };
    auto eat_comma = [&]() -> bool {
        while (p < len && (s[p] == ' ' || s[p] == '\t')) p++;
        if (p >= len || s[p] != ',') return false;
        p++; return true;
    };

    skip_ws_cmt();
    if (p == len) return true; // empty / comment-only -> 0 bytes!

    // `.byte 0x0f, 0x0b` (BUG() / ud2)
    if (p + 5 < len && dev_streq_cstr(s + p, 5, ".byte") && (s[p + 5] == ' ' || s[p + 5] == '\t')) {
        uint32_t sp = p + 5;
        while (sp < len && (s[sp] == ' ' || s[sp] == '\t')) sp++;
        if (sp + 10 <= len && dev_streq_cstr(s + sp, 4, "0x0f")) {
            sp += 4;
            while (sp < len && (s[sp] == ' ' || s[sp] == '\t' || s[sp] == ',')) sp++;
            if (sp + 4 <= len && dev_streq_cstr(s + sp, 4, "0x0b")) {
                p = sp + 4;
                if (check_end()) { out[0] = 0x0F; out[1] = 0x0B; olen = 2; return true; }
            }
        }
        return false;
    }

    // Optional `lock` prefix
    bool has_lock = false;
    if (p + 4 < len && dev_streq_cstr(s + p, 4, "lock") &&
        (s[p + 4] == ' ' || s[p + 4] == '\t' || s[p + 4] == ';' || s[p + 4] == '\n')) {
        has_lock = true; p += 4;
        skip_ws_cmt();
    }

    uint32_t ms = p;
    while (p < len && ((s[p] >= 'a' && s[p] <= 'z') || (s[p] >= '0' && s[p] <= '9'))) p++;
    uint32_t ml = p - ms;
    const char* m = s + ms;
    if (ml == 0) return false;

    // Zero-operand instructions
    if (!has_lock) {
        if (ml == 3 && dev_streq_cstr(m, 3, "ud2") && check_end())    { out[0]=0x0F; out[1]=0x0B; olen=2; return true; }
        if (ml == 3 && dev_streq_cstr(m, 3, "cli") && check_end())    { out[0]=0xFA; olen=1; return true; }
        if (ml == 3 && dev_streq_cstr(m, 3, "sti") && check_end())    { out[0]=0xFB; olen=1; return true; }
        if (ml == 3 && dev_streq_cstr(m, 3, "nop") && check_end())    { out[0]=0x90; olen=1; return true; }
        if (ml == 3 && dev_streq_cstr(m, 3, "cld") && check_end())    { out[0]=0xFC; olen=1; return true; }
        if (ml == 3 && dev_streq_cstr(m, 3, "std") && check_end())    { out[0]=0xFD; olen=1; return true; }
        if (ml == 5 && dev_streq_cstr(m, 5, "pause") && check_end())  { out[0]=0xF3; out[1]=0x90; olen=2; return true; }
        if (ml == 5 && dev_streq_cstr(m, 5, "cpuid") && check_end())  { out[0]=0x0F; out[1]=0xA2; olen=2; return true; }
        if (ml == 5 && dev_streq_cstr(m, 5, "rdtsc") && check_end())  { out[0]=0x0F; out[1]=0x31; olen=2; return true; }
        if (ml == 6 && dev_streq_cstr(m, 6, "lfence") && check_end()) { out[0]=0x0F; out[1]=0xAE; out[2]=0xE8; olen=3; return true; }
        if (ml == 6 && dev_streq_cstr(m, 6, "mfence") && check_end()) { out[0]=0x0F; out[1]=0xAE; out[2]=0xF0; olen=3; return true; }
        if (ml == 6 && dev_streq_cstr(m, 6, "sfence") && check_end()) { out[0]=0x0F; out[1]=0xAE; out[2]=0xF8; olen=3; return true; }
        if (ml == 3 && dev_streq_cstr(m, 3, "rep")) {
            skip_ws_cmt();
            if (p + 3 <= len && dev_streq_cstr(s + p, 3, "nop")) {
                p += 3;
                if (check_end()) { out[0]=0xF3; out[1]=0x90; olen=2; return true; }
            }
            return false;
        }
        // `pushf; pop %r64` / `pushfq; pop %r64`
        if ((ml == 5 && dev_streq_cstr(m, 5, "pushf")) || (ml == 6 && dev_streq_cstr(m, 6, "pushfq"))) {
            skip_ws_cmt();
            if (p + 3 < len && dev_streq_cstr(s + p, 3, "pop") && (s[p + 3] == ' ' || s[p + 3] == '\t' || s[p + 3] == 'q')) {
                p += (s[p + 3] == 'q') ? 4 : 3;
                uint8_t r = 0, sz = 0;
                if (parse_reg(r, sz) && sz == 8 && check_end()) {
                    out[olen++] = 0x9C;
                    if (r >= 8) out[olen++] = 0x41;
                    out[olen++] = (uint8_t)(0x58 + (r & 7));
                    return true;
                }
            }
            return false;
        }
        // `push %r64; popf` / `pushq %r64; popfq`
        if ((ml == 4 && dev_streq_cstr(m, 4, "push")) || (ml == 5 && dev_streq_cstr(m, 5, "pushq"))) {
            uint8_t r = 0, sz = 0;
            if (parse_reg(r, sz) && sz == 8) {
                skip_ws_cmt();
                if (p + 4 <= len && dev_streq_cstr(s + p, 4, "popf")) {
                    p += 4;
                    if (p < len && s[p] == 'q') p++;
                    if (check_end()) {
                        if (r >= 8) out[olen++] = 0x41;
                        out[olen++] = (uint8_t)(0x50 + (r & 7));
                        out[olen++] = 0x9D;
                        return true;
                    }
                }
            }
            return false;
        }
        // Port I/O: inb/inw/inl %dx, %al/%ax/%eax and outb/outw/outl %al/%ax/%eax, %dx
        if (ml == 3 && m[0] == 'i' && m[1] == 'n' && (m[2]=='b'||m[2]=='w'||m[2]=='l')) {
            uint8_t r1=0, sz1=0, r2=0, sz2=0;
            if (parse_reg(r1, sz1) && r1==2 && sz1==2 && eat_comma() && parse_reg(r2, sz2) && r2==0 && check_end()) {
                if (m[2]=='b' && sz2==1) { out[0]=0xEC; olen=1; return true; }
                if (m[2]=='w' && sz2==2) { out[0]=0x66; out[1]=0xED; olen=2; return true; }
                if (m[2]=='l' && sz2==4) { out[0]=0xED; olen=1; return true; }
            }
            return false;
        }
        if (ml == 4 && m[0] == 'o' && m[1] == 'u' && m[2] == 't' && (m[3]=='b'||m[3]=='w'||m[3]=='l')) {
            uint8_t r1=0, sz1=0, r2=0, sz2=0;
            if (parse_reg(r1, sz1) && r1==0 && eat_comma() && parse_reg(r2, sz2) && r2==2 && sz2==2 && check_end()) {
                if (m[3]=='b' && sz1==1) { out[0]=0xEE; olen=1; return true; }
                if (m[3]=='w' && sz1==2) { out[0]=0x66; out[1]=0xEF; olen=2; return true; }
                if (m[3]=='l' && sz1==4) { out[0]=0xEF; olen=1; return true; }
            }
            return false;
        }
        // bsf/bsr/popcnt %r, %r
        if ((ml == 3 || ml == 4) && (dev_streq_cstr(m, 3, "bsf") || dev_streq_cstr(m, 3, "bsr"))) {
            uint8_t rs=0, szs=0, rd=0, szd=0;
            if (parse_reg(rs, szs) && eat_comma() && parse_reg(rd, szd) && szs==szd && (szs==4||szs==8) && check_end()) {
                emit_rex(szs==8, rd, rs);
                out[olen++] = 0x0F;
                out[olen++] = (m[2] == 'f') ? 0xBC : 0xBD;
                out[olen++] = (uint8_t)(0xC0 | ((rd & 7) << 3) | (rs & 7));
                return true;
            }
            return false;
        }
        if ((ml == 7) && (dev_streq_cstr(m, 7, "popcntl") || dev_streq_cstr(m, 7, "popcntq"))) {
            uint8_t rs=0, szs=0, rd=0, szd=0;
            uint8_t want = (m[6] == 'q') ? 8 : 4;
            if (parse_reg(rs, szs) && eat_comma() && parse_reg(rd, szd) && szs==want && szd==want && check_end()) {
                out[olen++] = 0xF3;
                emit_rex(want==8, rd, rs);
                out[olen++] = 0x0F; out[olen++] = 0xB8;
                out[olen++] = (uint8_t)(0xC0 | ((rd & 7) << 3) | (rs & 7));
                return true;
            }
            return false;
        }
    }

    // [lock] btq/btsq/btrq/btcq %r64, (%r64)
    if ((ml == 3 && dev_streq_cstr(m, 3, "btq")) ||
        (ml == 4 && (dev_streq_cstr(m, 4, "btsq") || dev_streq_cstr(m, 4, "btrq") || dev_streq_cstr(m, 4, "btcq")))) {
        uint8_t rs=0, sz=0, base=0;
        if (parse_reg(rs, sz) && sz == 8 && eat_comma() && parse_mem_ind(base) && check_end()) {
            if (has_lock) out[olen++] = 0xF0;
            emit_rex(true, rs, base);
            out[olen++] = 0x0F;
            out[olen++] = (ml == 3) ? 0xA3 : ((m[2]=='s') ? 0xAB : ((m[2]=='r') ? 0xB3 : 0xBB));
            emit_modrm_ind(rs, base);
            return true;
        }
        return false;
    }
    // [lock] xadd{l,q} / cmpxchg{l,q} / xchg{l,q} %r, (%r)
    if ((ml == 5 && (dev_streq_cstr(m, 5, "xaddl") || dev_streq_cstr(m, 5, "xaddq") ||
                     dev_streq_cstr(m, 5, "xchgl") || dev_streq_cstr(m, 5, "xchgq"))) ||
        (ml == 8 && (dev_streq_cstr(m, 8, "cmpxchgl") || dev_streq_cstr(m, 8, "cmpxchgq")))) {
        uint8_t want = (m[ml - 1] == 'q') ? 8 : 4;
        uint8_t rs=0, sz=0, base=0;
        if (parse_reg(rs, sz) && sz == want && eat_comma() && parse_mem_ind(base) && check_end()) {
            if (has_lock) out[olen++] = 0xF0;
            emit_rex(want == 8, rs, base);
            if (ml == 8) { out[olen++] = 0x0F; out[olen++] = 0xB1; }
            else if (m[1] == 'a') { out[olen++] = 0x0F; out[olen++] = 0xC1; }
            else { out[olen++] = 0x87; }
            emit_modrm_ind(rs, base);
            return true;
        }
        return false;
    }
    // [lock] inc{l,q} / dec{l,q} (%r)
    if (ml == 4 && (dev_streq_cstr(m, 4, "incl") || dev_streq_cstr(m, 4, "incq") ||
                    dev_streq_cstr(m, 4, "decl") || dev_streq_cstr(m, 4, "decq"))) {
        uint8_t base=0;
        if (parse_mem_ind(base) && check_end()) {
            if (has_lock) out[olen++] = 0xF0;
            emit_rex(m[3] == 'q', 0, base);
            out[olen++] = 0xFF;
            emit_modrm_ind((m[0] == 'i') ? 0 : 1, base);
            return true;
        }
        return false;
    }
    // [lock] add/sub/and/or/xor{l,q} %r, (%r)
    if ((ml == 4 && (dev_streq_cstr(m, 4, "addl") || dev_streq_cstr(m, 4, "addq") ||
                     dev_streq_cstr(m, 4, "subl") || dev_streq_cstr(m, 4, "subq") ||
                     dev_streq_cstr(m, 4, "andl") || dev_streq_cstr(m, 4, "andq") ||
                     dev_streq_cstr(m, 4, "xorl") || dev_streq_cstr(m, 4, "xorq"))) ||
        (ml == 3 && (dev_streq_cstr(m, 3, "orl") || dev_streq_cstr(m, 3, "orq")))) {
        uint8_t want = (m[ml - 1] == 'q') ? 8 : 4;
        uint8_t rs=0, sz=0, base=0;
        if (parse_reg(rs, sz) && sz == want && eat_comma() && parse_mem_ind(base) && check_end()) {
            if (has_lock) out[olen++] = 0xF0;
            emit_rex(want == 8, rs, base);
            uint8_t opc = (m[0]=='a' && m[1]=='d') ? 0x01 :
                          (m[0]=='s') ? 0x29 :
                          (m[0]=='a') ? 0x21 :
                          (m[0]=='o') ? 0x09 : 0x31;
            out[olen++] = opc;
            emit_modrm_ind(rs, base);
            return true;
        }
        return false;
    }
    return false;
}

// ---- Full GNU Extended Inline Assembly (`asm` / `asm volatile` / `asm goto`) ----
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_inline_asm(int depth) {
    if constexpr (!ENABLE_INLINE_ASM) {
        cur.pos++;
        while (cur.kind() == TK_VOLATILE || cur.kind() == TK_CONST || cur.kind() == TK_INLINE || cur.kind() == TK_GOTO) cur.pos++;
        cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        cur.match(TK_SEMI);
        return;
    }
    cur.pos++; // consume TK_ASM
    bool is_goto = false;
    while (cur.kind() == TK_VOLATILE || cur.kind() == TK_CONST || cur.kind() == TK_INLINE || cur.kind() == TK_GOTO) {
        if (cur.kind() == TK_GOTO) is_goto = true;
        cur.pos++;
    }
    if (cur.kind() != TK_LPAREN) { cur.match(TK_SEMI); return; }
    uint32_t lp_save = cur.pos;
    cur.skip_balanced(TK_LPAREN, TK_RPAREN);
    uint32_t asm_end = (cur.pos > lp_save) ? (cur.pos - 1) : lp_save;
    cur.match(TK_SEMI);
    uint32_t after_semi = cur.pos;

    // Work inside [lp_save + 1, asm_end)
    TokCursor saved_cur = cur;
    cur.pos = lp_save + 1;
    cur.end = asm_end;

    // Helper: decode concatenated TK_STR tokens into dst[cap]
    auto decode_strs = [&](char* dst, uint32_t cap) -> uint32_t {
        uint32_t w = 0;
        while (cur.pos < cur.end && cur.kind() == TK_STR) {
            const char* s = cur.tok_str();
            uint32_t l = cur.tok_len();
            uint32_t i = (cur.tok_flags() & TF_WIDE) ? 2 : 1;
            uint32_t e = (l > 0) ? (l - 1) : 0;
            while (i < e) {
                int ch = (s[i] == '\\') ? (i++, decode_escape_char(s, i, e)) : (unsigned char)s[i++];
                if (w + 1 < cap) dst[w++] = (char)ch;
            }
            cur.pos++;
        }
        if (cap > 0) dst[w] = '\0';
        return w;
    };

    // 1. Decode template string (also record token span so Pass 7 re-decodes after nested-asm operands!)
    char* tpl = sc->asm_tpl;
    uint32_t tpl_tok_s = cur.pos;
    uint32_t tpl_len = decode_strs(tpl, 4095);
    uint32_t tpl_tok_e = cur.pos;

    // Fast path: empty barrier `asm volatile("" ::: "memory")` or `OPTIMIZER_HIDE_VAR`
    bool all_ws = true;
    for (uint32_t i = 0; i < tpl_len; i++) {
        char c = tpl[i];
        if (c != ' ' && c != '\t' && c != '\n' && c != '\r') { all_ws = false; break; }
    }
    if (all_ws && !is_goto) {
        // Handle tied input->output empty-template asm such as Linux `RELOC_HIDE` / `SHIFT_PERCPU_PTR`:
        //   `asm("" : "=r"(__ptr) : "0"(__p))` -> pure GPU IR `__ptr = __p;` (ZERO GAS!)
        if (cur.match(TK_COLON)) {
            uint32_t out_s[8], out_e[8], out_nl[8];
            uint64_t out_nh[8];
            int n_out = 0;
            while (cur.pos < cur.end && cur.kind() != TK_COLON) {
                uint64_t nh = 0; uint32_t nl = 0;
                if (cur.match(TK_LBRACK)) {
                    if (cur.kind() == TK_IDENT) { nh = cur.tok_val(); nl = cur.tok_len(); cur.pos++; }
                    cur.match(TK_RBRACK);
                }
                char cstr[32];
                decode_strs(cstr, 31);
                if (cur.kind() == TK_LPAREN) {
                    uint32_t es = cur.pos + 1;
                    cur.skip_balanced(TK_LPAREN, TK_RPAREN);
                    uint32_t ee = (cur.pos > es) ? (cur.pos - 1) : es;
                    if (n_out < 8) { out_s[n_out] = es; out_e[n_out] = ee; out_nh[n_out] = nh; out_nl[n_out] = nl; n_out++; }
                }
                if (!cur.match(TK_COMMA)) break;
            }
            uint32_t in_s[8] = {}, in_e[8] = {};
            bool has_tied[8] = {};
            uint32_t untied_in_s[8] = {}, untied_in_e[8] = {};
            int n_untied_in = 0;
            if (cur.match(TK_COLON)) {
                while (cur.pos < cur.end && cur.kind() != TK_COLON) {
                    if (cur.match(TK_LBRACK)) {
                        if (cur.kind() == TK_IDENT) cur.pos++;
                        cur.match(TK_RBRACK);
                    }
                    char cstr[32];
                    uint32_t clen = decode_strs(cstr, 31);
                    int tied = -1;
                    for (uint32_t ci = 0; ci < clen; ci++) {
                        if (cstr[ci] >= '0' && cstr[ci] <= '7') { tied = cstr[ci] - '0'; break; }
                        if (cstr[ci] == '[') {
                            uint32_t ns = ci + 1;
                            while (ci < clen && cstr[ci] != ']') ci++;
                            uint32_t nlen = ci - ns;
                            uint64_t th = fnv1a_hash(cstr + ns, nlen);
                            for (int oi = 0; oi < n_out; oi++) {
                                if (out_nl[oi] == nlen && out_nh[oi] == th) { tied = oi; break; }
                            }
                            break;
                        }
                    }
                    if (cur.kind() == TK_LPAREN) {
                        uint32_t is = cur.pos + 1;
                        cur.skip_balanced(TK_LPAREN, TK_RPAREN);
                        uint32_t ie = (cur.pos > is) ? (cur.pos - 1) : is;
                        if (tied >= 0 && tied < n_out && out_s[tied] < out_e[tied] && is < ie) {
                            in_s[tied] = is; in_e[tied] = ie; has_tied[tied] = true;
                        } else if (is < ie && n_untied_in < 8) {
                            untied_in_s[n_untied_in] = is; untied_in_e[n_untied_in] = ie; n_untied_in++;
                        }
                    }
                    if (!cur.match(TK_COMMA)) break;
                }
            }
            // Evaluate tied inputs into temp slots, untied inputs for side effects, and outputs (lvalue addr ONCE!)
            int32_t val_slot[8] = {};
            uint32_t in_tid[8] = {};
            for (int oi = 0; oi < n_out; oi++) {
                if (!has_tied[oi]) continue;
                cur.pos = in_s[oi]; cur.end = in_e[oi];
                ExprVal iv = gen_assign(depth + 1);
                in_tid[oi] = ty_decay(*env, iv.type_id);
                val_slot[oi] = alloc_stack(8, 8);
                a.mov_mr64(RBP, val_slot[oi], RAX);
            }
            for (int ui = 0; ui < n_untied_in; ui++) {
                cur.pos = untied_in_s[ui]; cur.end = untied_in_e[ui];
                gen_assign(depth + 1);
            }
            for (int oi = 0; oi < n_out; oi++) {
                if (out_s[oi] >= out_e[oi]) continue;
                cur.pos = out_s[oi]; cur.end = out_e[oi];
                ExprVal lv = gen_addr(depth + 1);
                if (has_tied[oi]) {
                    a.push(RAX);
                    a.mov_rm64(RAX, RBP, val_slot[oi]);
                    emit_cast(in_tid[oi], lv.type_id);
                    a.pop(RCX);
                    emit_store(lv.type_id, RCX, 0, lv.addr_space);
                }
            }
        }
        a.asm_barrier();
        cur = saved_cur;
        cur.pos = after_semi;
        return;
    }

    // Real inline assembly -> mark TU for hybrid GAS `.s` + `/usr/bin/as`!
    atomicOr(&env->has_real_asm, 1u);

    struct AsmOp {
        uint64_t name_hash;
        uint32_t name_off, name_len;
        uint32_t expr_s, expr_e;
        uint32_t expr_tid;
        uint32_t sym_id;
        int64_t  imm_val;
        int32_t  addr_slot;
        int32_t  val_slot;
        uint32_t lbl_off, lbl_len;
        uint8_t  kind;          // 0=reg, 1=mem_reg, 2=mem_sym, 3=imm_const, 4=imm_sym, 5=cc_flag, 6=goto_lbl
        uint8_t  reg;           // 0..15
        uint8_t  size_bytes;    // 1,2,4,8
        uint8_t  is_output;
        uint8_t  addr_space;    // 0=normal, 1=__seg_gs, 2=__seg_fs
        uint8_t  is_rw;
        uint8_t  is_early;
        uint8_t  cc_code;
        uint8_t  allow_reg;
        uint8_t  allow_mem;
        uint8_t  allow_imm;
        uint8_t  want_qreg;     // 'q'/'Q' -> prefer RAX/RCX/RDX/RBX
        uint8_t  is_reg_var;    // global register var (`current_stack_pointer` -> %rsp directly!)
        int8_t   fixed_reg;     // -1 if none, else 0..15
        int8_t   tied_to;       // -1 if none, else output idx
    };

    static constexpr int MAX_ASM_OPS = 24;
    AsmOp ops[MAX_ASM_OPS];
    int n_ops = 0;
    int n_outputs = 0;
    uint32_t clobber_mask = 0;

    auto parse_operand_list = [&](bool is_out) {
        while (cur.pos < cur.end && cur.kind() != TK_COLON) {
            if (n_ops >= MAX_ASM_OPS) {
                while (cur.pos < cur.end && cur.kind() != TK_COLON) cur.pos++;
                break;
            }
            AsmOp& op = ops[n_ops];
            memset(&op, 0, sizeof(op));
            op.fixed_reg = -1;
            op.tied_to = -1;
            op.is_output = is_out ? 1 : 0;
            op.size_bytes = 8;

            // Optional `[name]`
            if (cur.match(TK_LBRACK)) {
                if (cur.kind() == TK_IDENT) {
                    op.name_hash = cur.tok_val();
                    op.name_off  = cur.tok_off();
                    op.name_len  = cur.tok_len();
                    cur.pos++;
                }
                cur.match(TK_RBRACK);
            }

            // Constraint string
            char cstr[64];
            uint32_t clen = decode_strs(cstr, 63);
            uint32_t ci = 0;
            while (ci < clen && cstr[ci] != ',') {
                char ch = cstr[ci++];
                if (ch == '=') { op.is_output = 1; }
                else if (ch == '+') { op.is_output = 1; op.is_rw = 1; }
                else if (ch == '&') { op.is_early = 1; }
                else if (ch == '@' && ci + 2 <= clen && cstr[ci] == 'c' && cstr[ci+1] == 'c') {
                    ci += 2;
                    op.kind = 5; // cc_flag
                    op.cc_code = fc_parse_asm_cc_str(cstr + ci, clen - ci);
                    break;
                }
                else if (ch == 'a') { op.fixed_reg = RAX; op.allow_reg = 1; }
                else if (ch == 'b') { op.fixed_reg = RBX; op.allow_reg = 1; }
                else if (ch == 'c') { op.fixed_reg = RCX; op.allow_reg = 1; }
                else if (ch == 'd') { op.fixed_reg = RDX; op.allow_reg = 1; }
                else if (ch == 'S') { op.fixed_reg = RSI; op.allow_reg = 1; }
                else if (ch == 'D') { op.fixed_reg = RDI; op.allow_reg = 1; }
                else if (ch == 'A') { op.fixed_reg = RAX; op.allow_reg = 1; clobber_mask |= (1u << RDX); }
                else if (ch == 'q' || ch == 'Q') { op.allow_reg = 1; op.want_qreg = 1; }
                else if (ch == 'r' || ch == 'R' || ch == 'l' || ch == 'U') { op.allow_reg = 1; }
                else if (ch == 'g') { op.allow_reg = 1; op.allow_mem = 1; op.allow_imm = 1; }
                else if (ch == 'm' || ch == 'o' || ch == 'V') { op.allow_mem = 1; }
                else if (ch == 'p') { op.allow_imm = 1; op.allow_reg = 1; }
                else if (ch == 'i' || ch == 'n' || ch == 'N' || ch == 'I' || ch == 'J' ||
                         ch == 'K' || ch == 'L' || ch == 'M' || ch == 'e' || ch == 'Z' || ch == 's') {
                    op.allow_imm = 1;
                } else if (ch >= '0' && ch <= '9') {
                    int tidx = ch - '0';
                    while (ci < clen && cstr[ci] >= '0' && cstr[ci] <= '9') tidx = tidx * 10 + (cstr[ci++] - '0');
                    if (tidx < n_outputs) op.tied_to = (int8_t)tidx;
                } else if (ch == '[') {
                    uint32_t ns = ci;
                    while (ci < clen && cstr[ci] != ']') ci++;
                    uint32_t nl = ci - ns;
                    if (ci < clen) ci++;
                    uint64_t nh = fnv1a_hash(cstr + ns, nl);
                    for (int k = 0; k < n_outputs; k++) {
                        if (ops[k].name_len == nl && ops[k].name_hash == nh &&
                            dev_streq(cur.src + ops[k].name_off, ops[k].name_len, cstr + ns, nl)) {
                            op.tied_to = (int8_t)k; break;
                        }
                    }
                }
            }

            // Operand expression `( expr )`
            if (cur.kind() == TK_LPAREN) {
                op.expr_s = cur.pos + 1;
                cur.skip_balanced(TK_LPAREN, TK_RPAREN);
                op.expr_e = (cur.pos > op.expr_s) ? (cur.pos - 1) : op.expr_s;
            }
            n_ops++;
            if (is_out) n_outputs++;
            if (!cur.match(TK_COMMA)) break;
        }
    };

    // 2. Parse : outputs : inputs : clobbers : goto_labels
    if (cur.match(TK_COLON)) {
        parse_operand_list(true);
        if (cur.match(TK_COLON)) {
            parse_operand_list(false);
            if (cur.match(TK_COLON)) {
                // Clobbers
                while (cur.pos < cur.end && cur.kind() != TK_COLON) {
                    char cl[32];
                    uint32_t cll = decode_strs(cl, 31);
                    const char* r = (cll > 0 && cl[0] == '%') ? (cl + 1) : cl;
                    uint32_t rl = (cll > 0 && cl[0] == '%') ? (cll - 1) : cll;
                    clobber_mask |= fc_asm_clobber_reg_mask(r, rl);
                    if (!cur.match(TK_COMMA)) break;
                }
                if (cur.match(TK_COLON)) {
                    // Goto labels (`asm goto (... : : : : lbl1, lbl2)`)
                    while (cur.pos < cur.end && n_ops < MAX_ASM_OPS) {
                        if (cur.kind() == TK_IDENT) {
                            AsmOp& op = ops[n_ops++];
                            memset(&op, 0, sizeof(op));
                            op.kind = 6; // goto_lbl
                            op.name_hash = cur.tok_val();
                            op.name_off  = cur.tok_off();
                            op.name_len  = cur.tok_len();
                            op.lbl_off   = cur.tok_off();
                            op.lbl_len   = cur.tok_len();
                            op.fixed_reg = -1; op.tied_to = -1;
                            cur.pos++;
                        }
                        if (!cur.match(TK_COMMA)) break;
                    }
                }
            }
        }
    }

    // 3. Classify operands & allocate registers cleanly (avoiding conflicts + clobbers!)
    uint32_t used_regs = 0;
    // Pass 3a: reserve global register variables (e.g. ASM_CALL_CONSTRAINT `"+r"(current_stack_pointer)`) & fixed regs first!
    for (int i = 0; i < n_ops; i++) {
        if (ops[i].kind == 5 || ops[i].kind == 6) continue;
        if (ops[i].expr_s + 1 == ops[i].expr_e && cur.kinds[ops[i].expr_s] == TK_IDENT) {
            uint32_t ep = ops[i].expr_s;
            int32_t li = find_local(cur.vals[ep], cur.src + cur.offs[ep], cur.lens[ep]);
            if (li >= 0 && sc->locals[li].kind == 0 && sc->locals[li].known_kind == 3 &&
                ops[i].fixed_reg < 0 && ops[i].tied_to < 0 && ops[i].allow_reg) {
                // Local explicit register variable (`register unsigned long __val_gu asm("%rdx");`)!
                ops[i].fixed_reg = (int8_t)sc->locals[li].known_sym_id;
            }
            if (li < 0) {
                int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, cur.vals[ep], cur.src + cur.offs[ep], cur.lens[ep]);
                if (sid >= 0 && env->syms[sid].section == SEC_REGVAR) {
                    uint8_t rr = RSP;
                    if (env->syms[sid].asm_name_len > 0) {
                        const char* rn = tu_str_ptr(*env, cur.src, env->syms[sid].asm_name_off);
                        uint32_t rl = env->syms[sid].asm_name_len;
                        if (rl > 0 && rn[0] == '%') { rn++; rl--; }
                        if (dev_streq_cstr(rn, rl, "rsp") || dev_streq_cstr(rn, rl, "esp")) rr = RSP;
                        else if (dev_streq_cstr(rn, rl, "rbp") || dev_streq_cstr(rn, rl, "ebp")) rr = RBP;
                        else if (dev_streq_cstr(rn, rl, "rbx") || dev_streq_cstr(rn, rl, "ebx")) rr = RBX;
                    }
                    ops[i].kind = 0;
                    ops[i].fixed_reg = (int8_t)rr;
                    ops[i].reg = rr;
                    ops[i].size_bytes = 8;
                    ops[i].is_reg_var = 1;
                    used_regs |= (1u << rr);
                    continue;
                }
            }
        }
        if (ops[i].fixed_reg >= 0 && ops[i].tied_to < 0) {
            ops[i].kind = 0;
            ops[i].reg = (uint8_t)ops[i].fixed_reg;
            used_regs |= (1u << ops[i].reg);
        }
    }
    // Pass 3b: classify immediates & direct memory symbols
    for (int i = 0; i < n_ops; i++) {
        AsmOp& op = ops[i];
        if (op.kind == 5 || op.kind == 6 || op.fixed_reg >= 0 || op.tied_to >= 0) continue;
        if (!op.is_output && op.allow_imm) {
            int64_t iv = 0;
            if (is_range_pure_const(op.expr_s, op.expr_e, iv)) {
                op.kind = 3; op.imm_val = iv; continue;
            }
            uint32_t gsid = 0; int64_t gadd = 0;
            if (try_extract_global_sym_expr(op.expr_s, op.expr_e, false, gsid, gadd)) {
                op.kind = 4; op.sym_id = gsid; op.imm_val = gadd; continue;
            }
            // String-literal immediate `"i"(__FILE__)` (e.g. Linux CONFIG_DEBUG_BUGVERBOSE `__bug_table`)!
            uint32_t ss = op.expr_s, se = op.expr_e;
            while (ss + 1 < se && cur.kinds[ss] == TK_LPAREN && cur.kinds[se - 1] == TK_RPAREN) { ss++; se--; }
            if (ss < se && cur.kinds[ss] == TK_STR) {
                bool all_str = true;
                for (uint32_t sp = ss; sp < se; sp++) if (cur.kinds[sp] != TK_STR) { all_str = false; break; }
                if (all_str) {
                    TokCursor sc_str{cur.ts, ss, se, cur.dscr};
                    uint32_t slen = 0;
                    uint32_t roff = emit_string_to_rodata(sc_str, *env, slen);
                    op.kind = 7; op.imm_val = (int64_t)roff; continue;
                }
            }
            if (!op.allow_reg && !op.allow_mem) {
                TokCursor ec{cur.ts, op.expr_s, op.expr_e, cur.dscr};
                LocalTypedefTable lt = get_ltabs();
                ConstEval ev{ec, *env, 0, &lt};
                int64_t cv = ev.eval_cond();
                if (ec.pos == op.expr_e && !ev.failed) {
                    op.kind = 3; op.imm_val = cv; continue;
                }
            }
        }
        if (op.allow_mem && !op.allow_reg) {
            uint32_t gsid = 0; int64_t gadd = 0;
            if (try_extract_global_sym_expr(op.expr_s, op.expr_e, true, gsid, gadd)) {
                op.kind = 2; op.sym_id = gsid; op.imm_val = gadd; continue;
            }
            op.kind = 1; // mem_reg: will allocate addr reg below!
        } else {
            op.kind = 0; // general reg
        }
    }
    // Pass 3c: allocate GP registers for remaining reg and mem_reg operands
    static const uint8_t Q_POOL[14] = {RAX, RCX, RDX, RBX, RSI, RDI, R8, R9, R10, R11, R12, R13, R14, R15};
    static const uint8_t R_POOL[14] = {RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11, RBX, R12, R13, R14, R15};
    for (int i = 0; i < n_ops; i++) {
        AsmOp& op = ops[i];
        if (op.tied_to >= 0 || op.fixed_reg >= 0) continue;
        if (op.kind != 0 && op.kind != 1) continue;
        const uint8_t* pool = op.want_qreg ? Q_POOL : R_POOL;
        uint32_t avoid = used_regs | clobber_mask;
        int chosen = -1;
        for (int k = 0; k < 14; k++) {
            if (!(avoid & (1u << pool[k]))) { chosen = pool[k]; break; }
        }
        if (chosen < 0) {
            for (int k = 0; k < 14; k++) {
                if (!(used_regs & (1u << pool[k]))) { chosen = pool[k]; break; }
            }
        }
        if (chosen < 0) chosen = RAX;
        op.reg = (uint8_t)chosen;
        used_regs |= (1u << op.reg);
    }
    // Pass 3d: resolve tied inputs ("0" / "[name]")
    for (int i = 0; i < n_ops; i++) {
        if (ops[i].tied_to >= 0) {
            int t = ops[i].tied_to;
            ops[i].kind = ops[t].kind;
            ops[i].reg  = ops[t].reg;
            ops[i].sym_id = ops[t].sym_id;
            ops[i].imm_val = ops[t].imm_val;
        }
    }

    // 4. Evaluate all C operand expressions into dedicated stack temp slots (ZERO reg collisions!)
    for (int i = 0; i < n_ops; i++) {
        AsmOp& op = ops[i];
        if (op.kind == 6 || op.is_reg_var || op.expr_s >= op.expr_e) continue;
        cur.pos = op.expr_s;
        cur.end = op.expr_e;
        if (op.is_output) {
            if (op.kind == 2) {
                // Direct global mem symbol — just infer type size + addr_space
                uint32_t sa = a.pos, sr = a.num_relocs; bool sov = a.overflow;
                ExprVal v = gen_addr(depth + 1);
                a.pos = sa; a.num_relocs = sr; a.overflow = sov;
                op.expr_tid = v.type_id;
                op.addr_space = v.addr_space;
                uint32_t sz = env->types[v.type_id].size;
                op.size_bytes = (sz == 1 || sz == 2 || sz == 4 || sz == 8) ? (uint8_t)sz : 8;
            } else {
                ExprVal lv = gen_addr(depth + 1);
                op.expr_tid = lv.type_id;
                op.addr_space = lv.addr_space;
                uint32_t sz = env->types[lv.type_id].size;
                op.size_bytes = (sz == 1 || sz == 2 || sz == 4 || sz == 8) ? (uint8_t)sz : 8;
                op.addr_slot = alloc_stack(8, 8);
                a.mov_mr64(RBP, op.addr_slot, RAX);
                op.val_slot = alloc_stack(8, 8);
                if (op.kind == 1) {
                    // mem_reg: val_slot holds the lvalue ADDRESS to load into (%reg)!
                    a.mov_mr64(RBP, op.val_slot, RAX);
                } else if (op.is_rw && op.kind == 0) {
                    // "+r": load current value into val_slot!
                    emit_load(lv.type_id, RAX, 0, lv.addr_space);
                    a.mov_mr64(RBP, op.val_slot, RAX);
                }
            }
        } else {
            if (op.kind == 0) {
                ExprVal iv = gen_assign(depth + 1);
                uint32_t dt = ty_decay(*env, iv.type_id);
                op.expr_tid = dt;
                uint32_t sz = env->types[dt].size;
                op.size_bytes = (sz == 1 || sz == 2 || sz == 4 || sz == 8) ? (uint8_t)sz : 8;
                if (op.tied_to >= 0) {
                    // Tied input overwrites output's input val_slot!
                    a.mov_mr64(RBP, ops[op.tied_to].val_slot, RAX);
                    op.val_slot = ops[op.tied_to].val_slot;
                } else {
                    op.val_slot = alloc_stack(8, 8);
                    a.mov_mr64(RBP, op.val_slot, RAX);
                }
            } else if (op.kind == 1) {
                ExprVal lv = gen_addr(depth + 1);
                op.expr_tid = lv.type_id;
                op.addr_space = lv.addr_space;
                uint32_t sz = env->types[lv.type_id].size;
                op.size_bytes = (sz == 1 || sz == 2 || sz == 4 || sz == 8) ? (uint8_t)sz : 8;
                op.val_slot = alloc_stack(8, 8);
                a.mov_mr64(RBP, op.val_slot, RAX);
            } else if (op.kind == 2) {
                uint32_t sa = a.pos, sr = a.num_relocs; bool sov = a.overflow;
                ExprVal v = gen_addr(depth + 1);
                a.pos = sa; a.num_relocs = sr; a.overflow = sov;
                op.expr_tid = env->syms[op.sym_id].type_id;
                op.addr_space = v.addr_space;
                uint32_t sz = env->types[op.expr_tid].size;
                op.size_bytes = (sz == 1 || sz == 2 || sz == 4 || sz == 8) ? (uint8_t)sz : 8;
            }
        }
    }

    // 5. Save any callee-saved registers used or clobbered by this asm block into [rbp - slot] (RSP untouched!)
    static const uint8_t CALLEE_R[5] = {RBX, R12, R13, R14, R15};
    uint32_t touch_mask = used_regs | clobber_mask;
    int32_t csave_slot[5] = {0, 0, 0, 0, 0};
    for (int r = 0; r < 5; r++) {
        if (touch_mask & (1u << CALLEE_R[r])) {
            csave_slot[r] = alloc_stack(8, 8);
            a.mov_mr64(RBP, csave_slot[r], CALLEE_R[r]);
        }
    }

    // 6. Load input / read-write / mem_reg registers right before IR_INLINE_ASM!
    for (int i = 0; i < n_ops; i++) {
        const AsmOp& op = ops[i];
        if (op.is_reg_var) continue;
        if (op.kind == 0) {
            if (!op.is_output || op.is_rw) {
                a.mov_rm64(op.reg, RBP, op.val_slot);
            }
        } else if (op.kind == 1) {
            a.mov_rm64(op.reg, RBP, op.val_slot);
        }
    }

    // 7. Re-decode template (Pass 4 nested `asm` operands may have reused sc->asm_tpl!) and instantiate -> env.asm_text!
    cur.pos = tpl_tok_s;
    cur.end = tpl_tok_e;
    tpl_len = decode_strs(tpl, 4095);
    for (int i = 0; i < n_ops; i++) {
        if ((ops[i].kind == 2 || ops[i].kind == 4) && ops[i].sym_id < env->num_syms) {
            env->syms[ops[i].sym_id].is_referenced = 2;
        }
    }
    char* inst = sc->asm_inst;
    uint32_t ipos = 0;
    const uint32_t icap = 8190;
    auto putc_i = [&](char c) { if (ipos < icap) inst[ipos++] = c; };
    auto puts_i = [&](const char* s, uint32_t l) { for (uint32_t k = 0; k < l && ipos < icap; k++) inst[ipos++] = s[k]; };
    auto put_cstr = [&](const char* s) { while (*s && ipos < icap) inst[ipos++] = *s++; };
    auto put_i64 = [&](int64_t v) {
        if (v < 0) { putc_i('-'); v = -v; }
        char tmp[24]; int k = 0;
        uint64_t u = (uint64_t)v;
        do { tmp[k++] = '0' + (char)(u % 10); u /= 10; } while (u);
        while (k--) putc_i(tmp[k]);
    };
    auto put_reg = [&](uint8_t r, char mod, uint8_t sz, bool no_pct) {
        static const char* R64[16] = {"rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi","r8","r9","r10","r11","r12","r13","r14","r15"};
        static const char* R32[16] = {"eax","ecx","edx","ebx","esp","ebp","esi","edi","r8d","r9d","r10d","r11d","r12d","r13d","r14d","r15d"};
        static const char* R16[16] = {"ax","cx","dx","bx","sp","bp","si","di","r8w","r9w","r10w","r11w","r12w","r13w","r14w","r15w"};
        static const char* R8L[16] = {"al","cl","dl","bl","spl","bpl","sil","dil","r8b","r9b","r10b","r11b","r12b","r13b","r14b","r15b"};
        static const char* R8H[4]  = {"ah","ch","dh","bh"};
        if (!no_pct) putc_i('%');
        if (mod == 'h' && r < 4) put_cstr(R8H[r]);
        else if (mod == 'b' || (mod == 0 && sz == 1)) put_cstr(R8L[r & 15]);
        else if (mod == 'w' || (mod == 0 && sz == 2)) put_cstr(R16[r & 15]);
        else if (mod == 'k' || (mod == 0 && sz == 4)) put_cstr(R32[r & 15]);
        else put_cstr(R64[r & 15]);
    };
    auto put_sym_name = [&](uint32_t sid) {
        const SymRec& s = env->syms[sid];
        if (s.asm_name_len > 0) puts_i(tu_str_ptr(*env, cur.src, s.asm_name_off), s.asm_name_len);
        else puts_i(tu_str_ptr(*env, cur.src, s.name_off), s.name_len);
    };

    uint32_t uniq_id = func_sym_id * 1024u + (asm_seq++);
    uint32_t ti = 0;
    bool in_dialect = false;
    while (ti < tpl_len) {
        char c = tpl[ti++];
        if (c == '{') {
            // Only enter AT&T/Intel dialect mode `{att|intel}` if matching `|` precedes `}`!
            bool has_bar = false;
            for (uint32_t k = ti; k < tpl_len && tpl[k] != '}' && tpl[k] != '\n'; k++) {
                if (tpl[k] == '|') { has_bar = true; break; }
            }
            if (has_bar) { in_dialect = true; continue; }
            putc_i(c); continue;
        }
        if (c == '|' && in_dialect) {
            while (ti < tpl_len && tpl[ti] != '}') ti++;
            if (ti < tpl_len) ti++;
            in_dialect = false;
            continue;
        }
        if (c == '}' && in_dialect) { in_dialect = false; continue; }
        if (c != '%') { putc_i(c); continue; }
        if (ti >= tpl_len) { putc_i('%'); break; }
        char nc = tpl[ti];
        if (nc == '%') { putc_i('%'); ti++; continue; }
        if (nc == '=') { put_i64((int64_t)uniq_id); ti++; continue; }
        if (nc == '{' || nc == '}' || nc == '|') { putc_i(nc); ti++; continue; }

        char mod = 0;
        if (nc == 'b' || nc == 'h' || nc == 'w' || nc == 'k' || nc == 'q' ||
            nc == 'c' || nc == 'n' || nc == 'P' || nc == 'a' || nc == 'l' ||
            nc == 'z' || nc == 'V' || nc == 'p') {
            mod = nc; ti++;
        }
        int op_idx = -1;
        if (ti < tpl_len && tpl[ti] == '[') {
            ti++;
            uint32_t ns = ti;
            while (ti < tpl_len && tpl[ti] != ']') ti++;
            uint32_t nl = ti - ns;
            if (ti < tpl_len) ti++;
            uint64_t nh = fnv1a_hash(tpl + ns, nl);
            for (int k = 0; k < n_ops; k++) {
                if (ops[k].name_len == nl && ops[k].name_hash == nh &&
                    dev_streq(cur.src + ops[k].name_off, ops[k].name_len, tpl + ns, nl)) {
                    op_idx = k; break;
                }
            }
        } else if (ti < tpl_len && tpl[ti] >= '0' && tpl[ti] <= '9') {
            int idx = tpl[ti++] - '0';
            if (ti < tpl_len && tpl[ti] >= '0' && tpl[ti] <= '9' && (idx * 10 + (tpl[ti] - '0')) < n_ops) {
                idx = idx * 10 + (tpl[ti++] - '0');
            }
            if (idx < n_ops) op_idx = idx;
        }

        if (op_idx < 0) {
            putc_i('%'); if (mod) putc_i(mod);
            continue;
        }

        const AsmOp& op = ops[op_idx];
        if (mod == 'z') {
            putc_i(op.size_bytes == 1 ? 'b' : (op.size_bytes == 2 ? 'w' : (op.size_bytes == 4 ? 'l' : 'q')));
            continue;
        }
        if (op.kind == 6 || mod == 'l') {
            // C goto label: .Lclbl_<func_sym_id>[_i<inline_id>]_<name>
            put_cstr(".Lclbl_"); put_i64((int64_t)func_sym_id);
            if (cur_inline_id > 0) { put_cstr("_i"); put_i64((int64_t)cur_inline_id); }
            putc_i('_');
            puts_i(cur.src + op.lbl_off, op.lbl_len);
        } else if (op.kind == 0) {
            put_reg(op.reg, (mod == 'V') ? 'q' : mod, op.size_bytes, mod == 'V');
        } else if (op.kind == 1) {
            if (mod == 'a' || mod == 'P' || mod == 'c') {
                put_reg(op.reg, 'q', 8, false);
            } else {
                if (op.addr_space == 1) put_cstr("%gs:");
                else if (op.addr_space == 2) put_cstr("%fs:");
                putc_i('('); put_reg(op.reg, 'q', 8, false); putc_i(')');
            }
        } else if (op.kind == 2) {
            if (mod != 'c' && mod != 'P' && mod != 'a') {
                if (op.addr_space == 1) put_cstr("%gs:");
                else if (op.addr_space == 2) put_cstr("%fs:");
            }
            put_sym_name(op.sym_id);
            if (op.imm_val > 0) { putc_i('+'); put_i64(op.imm_val); }
            else if (op.imm_val < 0) { put_i64(op.imm_val); }
            if (mod != 'c' && mod != 'P' && mod != 'a') put_cstr("(%rip)");
        } else if (op.kind == 3) {
            int64_t v = (mod == 'n') ? -op.imm_val : op.imm_val;
            if (mod != 'c' && mod != 'n' && mod != 'P' && mod != 'a') putc_i('$');
            put_i64(v);
        } else if (op.kind == 4) {
            if (mod != 'c' && mod != 'P' && mod != 'a') putc_i('$');
            put_sym_name(op.sym_id);
            if (op.imm_val > 0) { putc_i('+'); put_i64(op.imm_val); }
            else if (op.imm_val < 0) { put_i64(op.imm_val); }
        } else if (op.kind == 7) {
            if (mod != 'c' && mod != 'P' && mod != 'a') putc_i('$');
            put_cstr("__gpucc_rodata");
            if (op.imm_val > 0) { putc_i('+'); put_i64(op.imm_val); }
        }
    }
    putc_i('\n');

    uint8_t raw_b[16]; uint8_t raw_len = 0;
    if (!is_goto && fc_try_encode_simple_asm(inst, ipos, raw_b, raw_len)) {
        if (raw_len > 0) a.raw_bytes(raw_b, raw_len);
    } else {
        uint32_t aoff = tu_alloc_asm_text(*env, ipos + 1);
        if (aoff != UINT32_MAX) {
            for (uint32_t k = 0; k < ipos; k++) env->asm_text[aoff + k] = inst[k];
            env->asm_text[aoff + ipos] = '\0';
            a.inline_asm(aoff, ipos);
        }
    }

    // 8. Capture `=@cc*` flag outputs IMMEDIATELY (before any instruction can modify EFLAGS!)
    for (int i = 0; i < n_ops; i++) {
        const AsmOp& op = ops[i];
        if (op.is_output && op.kind == 5) {
            a.setcc(op.cc_code, R11);
            a.mov_mr64(RBP, op.val_slot, R11);
        }
    }

    // 9. Spill all register outputs to their val_slots
    for (int i = 0; i < n_ops; i++) {
        const AsmOp& op = ops[i];
        if (op.is_output && op.kind == 0 && !op.is_reg_var) {
            a.mov_mr64(RBP, op.val_slot, op.reg);
        }
    }

    // 10. Restore callee-saved registers!
    for (int r = 0; r < 5; r++) {
        if (touch_mask & (1u << CALLEE_R[r])) {
            a.mov_rm64(CALLEE_R[r], RBP, csave_slot[r]);
        }
    }

    // 11. Write all register / cc_flag outputs back to their C lvalues!
    for (int i = 0; i < n_ops; i++) {
        const AsmOp& op = ops[i];
        if (op.is_reg_var) continue;
        if (op.is_output && (op.kind == 0 || op.kind == 5) && op.addr_slot != 0) {
            a.mov_rm64(RAX, RBP, op.val_slot);
            a.mov_rm64(RCX, RBP, op.addr_slot);
            emit_store(op.expr_tid, RCX, 0, op.addr_space);
        }
    }

    cur = saved_cur;
    cur.pos = after_semi;
}

