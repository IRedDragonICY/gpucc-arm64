#include "host/asm/mini_elf_builder.hpp"
#include "host/elf/elf_merge.hpp"
#include <cstring>

namespace host_mini_asm {

using namespace elf64;

MiniElfBuilder::MiniElfBuilder() {
    secs.emplace_back(); // index 0 = SHT_NULL
}

uint32_t MiniElfBuilder::get_or_add_sec(std::string_view name, uint64_t flags, uint64_t align) {
    std::string key(name);
    auto it = sec_map.find(key);
    if (it != sec_map.end()) {
        MiniElfSec& s = secs[it->second];
        s.sh_flags |= flags;
        if (align > s.sh_addralign) s.sh_addralign = align;
        return it->second;
    }
    uint32_t idx = (uint32_t)secs.size();
    MiniElfSec s;
    s.name = key;
    s.sh_type = SHT_PROGBITS;
    s.sh_flags = flags;
    s.sh_addralign = align ? align : 1;
    secs.push_back(std::move(s));
    sec_map[std::move(key)] = idx;
    return idx;
}

int32_t MiniElfBuilder::intern_sym(std::string_view name) {
    std::string key(name);
    auto it = sym_map.find(key);
    if (it != sym_map.end()) return it->second;
    int32_t idx = (int32_t)syms.size();
    MiniElfSym s;
    s.name = key;
    s.bind = STB_GLOBAL;
    s.type = STT_NOTYPE;
    s.sec_idx = 0;
    syms.push_back(std::move(s));
    sym_map[std::move(key)] = idx;
    return idx;
}

int32_t MiniElfBuilder::define_func_sym(
    std::string_view name, uint8_t linkage, uint8_t is_weak,
    uint32_t sec_idx, uint64_t val, uint64_t sz)
{
    int32_t idx = intern_sym(name);
    MiniElfSym& s = syms[idx];
    s.bind = (linkage == LINK_GLOBAL)
                 ? (is_weak ? STB_WEAK : STB_GLOBAL)
                 : STB_LOCAL;
    s.type = STT_FUNC;
    s.sec_idx = (uint16_t)sec_idx;
    s.value = val;
    s.size = sz;
    return idx;
}

int32_t MiniElfBuilder::define_label_sym(std::string_view name, uint32_t sec_idx, uint64_t val) {
    int32_t idx = intern_sym(name);
    MiniElfSym& s = syms[idx];
    if (s.sec_idx == 0) {
        s.bind = STB_LOCAL;
        s.type = STT_NOTYPE;
        s.sec_idx = (uint16_t)sec_idx;
        s.value = val;
        s.size = 0;
    }
    return idx;
}

bool MiniElfBuilder::define_alias(
    std::string_view name, std::string_view tgt, uint8_t linkage, uint8_t is_weak)
{
    auto it = sym_map.find(std::string(tgt));
    if (it == sym_map.end() || syms[it->second].sec_idx == 0) return false;
    const MiniElfSym ts = syms[it->second];
    int32_t idx = intern_sym(name);
    MiniElfSym& s = syms[idx];
    s.bind = (linkage == LINK_GLOBAL)
                 ? (is_weak ? STB_WEAK : STB_GLOBAL)
                 : STB_LOCAL;
    s.type = ts.type;
    s.sec_idx = ts.sec_idx;
    s.value = ts.value;
    s.size = ts.size;
    return true;
}

void MiniElfBuilder::emit_elf(std::vector<uint8_t>& out) const {
    uint32_t num_csecs = (uint32_t)secs.size() - 1;

    std::vector<uint32_t> loc_ids, glb_ids;
    loc_ids.reserve(syms.size());
    glb_ids.reserve(syms.size());
    std::vector<uint32_t> sym_to_elf(syms.size(), 0);
    for (uint32_t i = 0; i < syms.size(); i++) {
        if (syms[i].bind == STB_LOCAL) loc_ids.push_back(i);
        else glb_ids.push_back(i);
    }
    uint32_t local_base = 1 + num_csecs;
    uint32_t first_global = local_base + (uint32_t)loc_ids.size();
    uint32_t total_syms = first_global + (uint32_t)glb_ids.size();
    for (uint32_t k = 0; k < loc_ids.size(); k++) sym_to_elf[loc_ids[k]] = local_base + k;
    for (uint32_t k = 0; k < glb_ids.size(); k++) sym_to_elf[glb_ids[k]] = first_global + k;

    std::vector<Sym> esyms(total_syms);
    memset(esyms.data(), 0, esyms.size() * sizeof(Sym));
    std::string strtab;
    strtab.reserve(total_syms * 18 + 64);
    strtab.push_back('\0');
    for (uint32_t s = 1; s <= num_csecs; s++) {
        esyms[s].st_info = STT_SECTION;
        esyms[s].st_shndx = (uint16_t)s;
    }
    auto emit_one_sym = [&](uint32_t eidx, uint32_t uidx) {
        const MiniElfSym& ms = syms[uidx];
        uint32_t noff = 0;
        if (!ms.name.empty()) {
            noff = (uint32_t)strtab.size();
            strtab.append(ms.name);
            strtab.push_back('\0');
        }
        esyms[eidx].st_name = noff;
        esyms[eidx].st_info = (uint8_t)((ms.bind << 4) | (ms.type & 0xf));
        esyms[eidx].st_shndx = ms.sec_idx;
        esyms[eidx].st_value = ms.value;
        esyms[eidx].st_size = ms.size;
    };
    for (uint32_t k = 0; k < loc_ids.size(); k++) emit_one_sym(local_base + k, loc_ids[k]);
    for (uint32_t k = 0; k < glb_ids.size(); k++) emit_one_sym(first_global + k, glb_ids[k]);

    uint32_t symtab_shndx = num_csecs + 1;
    uint32_t strtab_shndx = num_csecs + 2;
    uint32_t shstr_shndx  = num_csecs + 3;
    uint32_t gnustk_shndx = num_csecs + 4;

    std::string shstrtab;
    shstrtab.reserve(num_csecs * 24 + 128);
    shstrtab.push_back('\0');
    auto add_shstr = [&](const std::string& s) -> uint32_t {
        uint32_t o = (uint32_t)shstrtab.size();
        shstrtab.append(s); shstrtab.push_back('\0');
        return o;
    };
    std::vector<uint32_t> sec_nm(num_csecs + 1, 0), rela_nm(num_csecs + 1, 0);
    uint32_t n_relas = 0;
    for (uint32_t s = 1; s <= num_csecs; s++) {
        sec_nm[s] = add_shstr(secs[s].name);
        if (!secs[s].relocs.empty()) {
            rela_nm[s] = add_shstr(".rela" + secs[s].name);
            n_relas++;
        }
    }
    uint32_t nm_symtab = add_shstr(".symtab");
    uint32_t nm_strtab = add_shstr(".strtab");
    uint32_t nm_shstr  = add_shstr(".shstrtab");
    uint32_t nm_gnustk = add_shstr(".note.GNU-stack");
    uint32_t total_shdrs = gnustk_shndx + 1 + n_relas;

    out.clear();
    out.reserve(4096);
    out.resize(sizeof(Ehdr), 0);
    auto pad_to = [&](uint64_t al) -> uint64_t {
        uint64_t p = host_elf::align_up64(out.size(), al);
        if (p > out.size()) out.resize(p, 0);
        return p;
    };
    auto app_raw = [&](const void* ptr, size_t n) {
        if (!n) return;
        size_t p = out.size();
        out.resize(p + n);
        memcpy(out.data() + p, ptr, n);
    };

    std::vector<Shdr> shdrs(total_shdrs);
    memset(shdrs.data(), 0, shdrs.size() * sizeof(Shdr));

    for (uint32_t s = 1; s <= num_csecs; s++) {
        const MiniElfSec& ms = secs[s];
        shdrs[s].sh_name = sec_nm[s];
        shdrs[s].sh_type = ms.sh_type;
        shdrs[s].sh_flags = ms.sh_flags;
        shdrs[s].sh_addralign = ms.sh_addralign;
        uint64_t al = ms.sh_addralign < 16 ? 16 : ms.sh_addralign;
        shdrs[s].sh_offset = pad_to(al);
        shdrs[s].sh_size = ms.data.size();
        app_raw(ms.data.data(), ms.data.size());
    }

    shdrs[symtab_shndx].sh_name = nm_symtab;
    shdrs[symtab_shndx].sh_type = SHT_SYMTAB;
    shdrs[symtab_shndx].sh_offset = pad_to(16);
    shdrs[symtab_shndx].sh_size = esyms.size() * sizeof(Sym);
    shdrs[symtab_shndx].sh_link = strtab_shndx;
    shdrs[symtab_shndx].sh_info = first_global;
    shdrs[symtab_shndx].sh_addralign = 8;
    shdrs[symtab_shndx].sh_entsize = sizeof(Sym);
    app_raw(esyms.data(), esyms.size() * sizeof(Sym));

    shdrs[strtab_shndx].sh_name = nm_strtab;
    shdrs[strtab_shndx].sh_type = SHT_STRTAB;
    shdrs[strtab_shndx].sh_offset = pad_to(16);
    shdrs[strtab_shndx].sh_size = strtab.size();
    shdrs[strtab_shndx].sh_addralign = 1;
    app_raw(strtab.data(), strtab.size());

    shdrs[shstr_shndx].sh_name = nm_shstr;
    shdrs[shstr_shndx].sh_type = SHT_STRTAB;
    shdrs[shstr_shndx].sh_offset = pad_to(16);
    shdrs[shstr_shndx].sh_size = shstrtab.size();
    shdrs[shstr_shndx].sh_addralign = 1;
    app_raw(shstrtab.data(), shstrtab.size());

    shdrs[gnustk_shndx].sh_name = nm_gnustk;
    shdrs[gnustk_shndx].sh_type = SHT_PROGBITS;
    shdrs[gnustk_shndx].sh_offset = pad_to(16);
    shdrs[gnustk_shndx].sh_size = 0;
    shdrs[gnustk_shndx].sh_addralign = 1;

    uint32_t ridx = gnustk_shndx + 1;
    std::vector<Rela> relbuf;
    for (uint32_t s = 1; s <= num_csecs; s++) {
        if (secs[s].relocs.empty()) continue;
        relbuf.clear();
        relbuf.reserve(secs[s].relocs.size());
        for (const auto& pr : secs[s].relocs) {
            uint32_t esym = (pr.sym_idx < 0) ? (uint32_t)(-(pr.sym_idx + 1)) : sym_to_elf[pr.sym_idx];
            relbuf.push_back(Rela{pr.offset, ((uint64_t)esym << 32) | pr.rtype, pr.addend});
        }
        shdrs[ridx].sh_name = rela_nm[s];
        shdrs[ridx].sh_type = SHT_RELA;
        shdrs[ridx].sh_flags = SHF_INFO_LINK;
        shdrs[ridx].sh_offset = pad_to(16);
        shdrs[ridx].sh_size = relbuf.size() * sizeof(Rela);
        shdrs[ridx].sh_link = symtab_shndx;
        shdrs[ridx].sh_info = s;
        shdrs[ridx].sh_addralign = 8;
        shdrs[ridx].sh_entsize = sizeof(Rela);
        app_raw(relbuf.data(), relbuf.size() * sizeof(Rela));
        ridx++;
    }

    uint64_t shoff = pad_to(16);
    app_raw(shdrs.data(), shdrs.size() * sizeof(Shdr));

    Ehdr eh{};
    eh.e_ident[0] = 0x7f; eh.e_ident[1] = 'E'; eh.e_ident[2] = 'L'; eh.e_ident[3] = 'F';
    eh.e_ident[4] = 2; eh.e_ident[5] = 1; eh.e_ident[6] = 1;
    eh.e_type = ET_REL;
    eh.e_machine = EM_X86_64;
    eh.e_version = 1;
    eh.e_shoff = shoff;
    eh.e_ehsize = sizeof(Ehdr);
    eh.e_shentsize = sizeof(Shdr);
    eh.e_shnum = (uint16_t)total_shdrs;
    eh.e_shstrndx = (uint16_t)shstr_shndx;
    memcpy(out.data(), &eh, sizeof(Ehdr));
}

bool MiniFuncAsmCtx::resolve_all(MiniElfBuilder& elf) {
    for (const auto& fx : fixups) {
        auto it = clabels.find(fx.label);
        if (it == clabels.end()) return false;
        uint32_t tsec = it->second.sec_idx;
        uint32_t toff = it->second.offset;
        MiniElfSec& fsec = elf.secs[fx.fix_sec];
        if (fx.rtype == R_X86_64_PC32 && fx.fix_sec == tsec) {
            int64_t rel = (int64_t)toff - (int64_t)fx.fix_off + fx.addend;
            uint32_t v = (uint32_t)(int32_t)rel;
            fsec.data[fx.fix_off + 0] = (uint8_t)(v & 0xFF);
            fsec.data[fx.fix_off + 1] = (uint8_t)((v >> 8) & 0xFF);
            fsec.data[fx.fix_off + 2] = (uint8_t)((v >> 16) & 0xFF);
            fsec.data[fx.fix_off + 3] = (uint8_t)((v >> 24) & 0xFF);
        } else {
            fsec.relocs.push_back({fx.fix_off, -(int32_t)tsec - 1, fx.rtype, (int64_t)toff + fx.addend});
        }
    }
    return true;
}

} // namespace host_mini_asm
