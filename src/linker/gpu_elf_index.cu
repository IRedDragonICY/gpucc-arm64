#include "linker/gpu_linker.hpp"
#include "core/dev_utils.cuh"
#include <cuda_runtime.h>
#include <cstdio>
#include <cstring>

namespace gpu_linker {

namespace {

__device__ __forceinline__ uint32_t dev_find_obj_by_sec(
    const GpuObjMeta* objs, uint32_t num_objs, uint32_t flat_sec)
{
    uint32_t lo = 0, hi = num_objs;
    while (lo + 1u < hi) {
        uint32_t mid = lo + ((hi - lo) >> 1);
        if (objs[mid].sec_base <= flat_sec) lo = mid;
        else hi = mid;
    }
    return lo;
}

__device__ __forceinline__ uint32_t dev_find_obj_by_sym(
    const GpuObjMeta* objs, uint32_t num_objs, uint32_t flat_sym)
{
    uint32_t lo = 0, hi = num_objs;
    while (lo + 1u < hi) {
        uint32_t mid = lo + ((hi - lo) >> 1);
        if (objs[mid].sym_base <= flat_sym) lo = mid;
        else hi = mid;
    }
    return lo;
}

__device__ __forceinline__ uint32_t dev_strnlen_safe(const char* s, uint64_t max_len) {
    uint32_t n = 0;
    while ((uint64_t)n < max_len && s[n] != '\0') n++;
    return n;
}

// Kernel 1: Parse ELF64 headers & section header tables for all input objects in parallel
__global__ void k_parse_obj_headers(
    const uint8_t*  d_blob,
    uint64_t        blob_size,
    const uint64_t* d_obj_offs,
    const uint64_t* d_obj_sizes,
    uint32_t        num_objs,
    GpuObjMeta*     d_objs,
    uint32_t*       d_err_obj_idx)
{
    uint32_t oi = blockIdx.x * blockDim.x + threadIdx.x;
    if (oi >= num_objs) return;

    GpuObjMeta m;
    memset(&m, 0, sizeof(m));
    m.buf_off         = d_obj_offs[oi];
    m.buf_size        = d_obj_sizes[oi];
    m.symtab_shndx    = INVALID_U32;
    m.strtab_shndx    = INVALID_U32;
    m.shstr_shndx     = INVALID_U32;
    m.shndx_ext_shndx = INVALID_U32;

    if (m.buf_size < sizeof(elf64::Ehdr) || m.buf_off + m.buf_size > blob_size) {
        atomicMin(d_err_obj_idx, oi);
        d_objs[oi] = m;
        return;
    }

    const uint8_t* buf = d_blob + m.buf_off;
    const auto* eh = reinterpret_cast<const elf64::Ehdr*>(buf);
    if (eh->e_ident[0] != 0x7f || eh->e_ident[1] != 'E' ||
        eh->e_ident[2] != 'L'  || eh->e_ident[3] != 'F' ||
        eh->e_type != ET_REL   || eh->e_machine != elf64::EM_X86_64) {
        atomicMin(d_err_obj_idx, oi);
        d_objs[oi] = m;
        return;
    }

    if (eh->e_shoff == 0 || eh->e_shoff + sizeof(elf64::Shdr) > m.buf_size) {
        atomicMin(d_err_obj_idx, oi);
        d_objs[oi] = m;
        return;
    }

    const auto* sh = reinterpret_cast<const elf64::Shdr*>(buf + eh->e_shoff);
    uint32_t nsh = eh->e_shnum;
    if (nsh == 0) nsh = (uint32_t)sh[0].sh_size;
    if (eh->e_shoff + (uint64_t)nsh * sizeof(elf64::Shdr) > m.buf_size) {
        atomicMin(d_err_obj_idx, oi);
        d_objs[oi] = m;
        return;
    }

    uint32_t shstrndx = eh->e_shstrndx;
    if (shstrndx == SHN_XINDEX) shstrndx = sh[0].sh_link;

    m.num_secs    = nsh;
    m.shstr_shndx = (shstrndx < nsh) ? shstrndx : INVALID_U32;
    if (m.shstr_shndx != INVALID_U32 &&
        sh[m.shstr_shndx].sh_offset + sh[m.shstr_shndx].sh_size <= m.buf_size) {
        m.shstr_off  = sh[m.shstr_shndx].sh_offset;
        m.shstr_size = sh[m.shstr_shndx].sh_size;
    }

    uint32_t reloc_sum = 0;
    for (uint32_t i = 0; i < nsh; i++) {
        uint32_t st = sh[i].sh_type;
        if (st == elf64::SHT_SYMTAB) {
            m.symtab_shndx = i;
            if (sh[i].sh_offset + sh[i].sh_size <= m.buf_size) {
                m.symtab_off = sh[i].sh_offset;
                m.num_syms   = (uint32_t)(sh[i].sh_size / sizeof(elf64::Sym));
            }
            if (sh[i].sh_link < nsh) {
                m.strtab_shndx = sh[i].sh_link;
                const auto& str_sh = sh[m.strtab_shndx];
                if (str_sh.sh_offset + str_sh.sh_size <= m.buf_size) {
                    m.strtab_off  = str_sh.sh_offset;
                    m.strtab_size = str_sh.sh_size;
                }
            }
        } else if (st == SHT_SYMTAB_SHNDX) {
            m.shndx_ext_shndx = i;
            if (sh[i].sh_offset + sh[i].sh_size <= m.buf_size) {
                m.shndx_ext_off = sh[i].sh_offset;
            }
        } else if (st == elf64::SHT_RELA) {
            if (sh[i].sh_offset + sh[i].sh_size <= m.buf_size) {
                reloc_sum += (uint32_t)(sh[i].sh_size / sizeof(elf64::Rela));
            }
        }
    }
    m.num_relocs = reloc_sum;
    d_objs[oi]   = m;
}

// Kernel 2a: Index all input sections across all objects in parallel
__global__ void k_index_sections(
    const uint8_t*    d_blob,
    const GpuObjMeta* d_objs,
    uint32_t          num_objs,
    uint32_t          total_secs,
    GpuInSec*         d_in_secs)
{
    uint32_t flat = blockIdx.x * blockDim.x + threadIdx.x;
    if (flat >= total_secs) return;

    uint32_t oi = dev_find_obj_by_sec(d_objs, num_objs, flat);
    const GpuObjMeta& obj = d_objs[oi];
    uint32_t si = flat - obj.sec_base;

    const uint8_t* buf = d_blob + obj.buf_off;
    const auto* eh = reinterpret_cast<const elf64::Ehdr*>(buf);
    const auto* sh = reinterpret_cast<const elf64::Shdr*>(buf + eh->e_shoff);
    const auto& s  = sh[si];

    GpuInSec out;
    memset(&out, 0, sizeof(out));
    out.obj_idx        = oi;
    out.shndx          = si;
    out.sh_type        = s.sh_type;
    out.name_off       = s.sh_name;
    out.merged_sec_idx = INVALID_U32;
    out.sh_flags       = s.sh_flags;
    out.sh_offset      = s.sh_offset;
    out.sh_size        = s.sh_size;
    out.sh_addralign   = (s.sh_addralign > 0) ? s.sh_addralign : 1ULL;
    out.out_sec_offset = 0;
    out.out_vaddr      = 0;
    out.out_file_off   = INVALID_U64;

    if (obj.shstr_size > 0 && (uint64_t)s.sh_name < obj.shstr_size) {
        const char* nm = reinterpret_cast<const char*>(buf + obj.shstr_off + s.sh_name);
        out.name_len = dev_strnlen_safe(nm, obj.shstr_size - s.sh_name);
    } else {
        out.name_len = 0;
    }

    d_in_secs[flat] = out;
}

// Kernel 2b: Index all input symbols & compute 64-bit FNV-1a name hashes in parallel
__global__ void k_index_symbols(
    const uint8_t*    d_blob,
    const GpuObjMeta* d_objs,
    uint32_t          num_objs,
    uint32_t          total_syms,
    GpuInSym*         d_in_syms)
{
    uint32_t flat = blockIdx.x * blockDim.x + threadIdx.x;
    if (flat >= total_syms) return;

    uint32_t oi = dev_find_obj_by_sym(d_objs, num_objs, flat);
    const GpuObjMeta& obj = d_objs[oi];
    uint32_t syi = flat - obj.sym_base;

    const uint8_t* buf = d_blob + obj.buf_off;
    const auto* syms = reinterpret_cast<const elf64::Sym*>(buf + obj.symtab_off);
    const auto& s = syms[syi];

    GpuInSym out;
    memset(&out, 0, sizeof(out));
    out.obj_idx              = oi;
    out.sym_idx              = syi;
    out.name_off             = s.st_name;
    out.st_value             = s.st_value;
    out.st_size              = s.st_size;
    out.st_bind              = s.st_info >> 4;
    out.st_type              = s.st_info & 0xf;
    out.st_other             = s.st_other;
    out.local_flags          = 0;
    out.global_sym_idx       = -1;
    out.local_got_vaddr      = 0;
    out.local_gottpoff_vaddr = 0;

    uint32_t shndx_full = s.st_shndx;
    if (shndx_full == SHN_XINDEX && obj.shndx_ext_shndx != INVALID_U32) {
        const auto* xtab = reinterpret_cast<const uint32_t*>(buf + obj.shndx_ext_off);
        shndx_full = xtab[syi];
    }
    out.st_shndx_full = shndx_full;

    if (obj.strtab_size > 0 && s.st_name > 0 && (uint64_t)s.st_name < obj.strtab_size) {
        const char* nm = reinterpret_cast<const char*>(buf + obj.strtab_off + s.st_name);
        uint32_t nlen = dev_strnlen_safe(nm, obj.strtab_size - s.st_name);
        out.name_len  = nlen;
        out.name_hash = (nlen > 0) ? fnv1a_hash(nm, nlen) : 0ULL;
    } else {
        out.name_len  = 0;
        out.name_hash = 0ULL;
    }

    d_in_syms[flat] = out;
}

// Kernel 2c: Unpack all SHT_RELA entries into flat d_relocs[] (1 block per object, 256 threads/block)
__global__ void k_index_relocs(
    const uint8_t*    d_blob,
    const GpuObjMeta* d_objs,
    uint32_t          num_objs,
    GpuRelocWork*     d_relocs)
{
    uint32_t oi = blockIdx.x;
    if (oi >= num_objs) return;

    const GpuObjMeta& obj = d_objs[oi];
    if (obj.num_relocs == 0) return;

    const uint8_t* buf = d_blob + obj.buf_off;
    const auto* eh = reinterpret_cast<const elf64::Ehdr*>(buf);
    const auto* sh = reinterpret_cast<const elf64::Shdr*>(buf + eh->e_shoff);

    uint32_t cursor = obj.reloc_base;
    for (uint32_t si = 0; si < obj.num_secs; si++) {
        if (sh[si].sh_type != elf64::SHT_RELA) continue;
        if (sh[si].sh_offset + sh[si].sh_size > obj.buf_size) continue;
        uint32_t nr = (uint32_t)(sh[si].sh_size / sizeof(elf64::Rela));
        if (nr == 0) continue;

        uint32_t target_sec = (sh[si].sh_info < obj.num_secs)
                                  ? (obj.sec_base + sh[si].sh_info)
                                  : INVALID_U32;
        const auto* rels = reinterpret_cast<const elf64::Rela*>(buf + sh[si].sh_offset);
        for (uint32_t r = threadIdx.x; r < nr; r += blockDim.x) {
            const auto& re = rels[r];
            uint32_t sym_local = (uint32_t)(re.r_info >> 32);
            uint32_t r_type    = (uint32_t)(re.r_info & 0xFFFFFFFFULL);

            GpuRelocWork w;
            w.obj_idx           = oi;
            w.target_in_sec_idx = target_sec;
            w.in_sym_idx        = (sym_local < obj.num_syms)
                                      ? (obj.sym_base + sym_local)
                                      : INVALID_U32;
            w.r_type            = r_type;
            w.r_offset          = re.r_offset;
            w.r_addend          = re.r_addend;
            d_relocs[cursor + r] = w;
        }
        cursor += nr;
    }
}

} // namespace

void GpuIndexOutput::release_device() {
    if (d_objs)   { cudaFree(d_objs);   d_objs   = nullptr; }
    if (d_in_secs){ cudaFree(d_in_secs);d_in_secs = nullptr; }
    if (d_in_syms){ cudaFree(d_in_syms);d_in_syms = nullptr; }
    if (d_relocs) { cudaFree(d_relocs); d_relocs = nullptr; }
}

bool gpu_elf_index_objects(
    const uint8_t*               d_obj_blob,
    size_t                       blob_size,
    const std::vector<uint64_t>& obj_offsets,
    const std::vector<uint64_t>& obj_sizes,
    GpuIndexOutput&              out,
    std::string&                 err_msg)
{
    out.release_device();
    uint32_t num_objs = (uint32_t)obj_offsets.size();
    out.num_objs = num_objs;
    if (num_objs == 0) return true;

    uint64_t* d_offs  = nullptr;
    uint64_t* d_sizes = nullptr;
    uint32_t* d_err   = nullptr;

    cudaError_t ce = cudaSuccess;
    auto fail = [&](const char* where) -> bool {
        if (d_offs)  cudaFree(d_offs);
        if (d_sizes) cudaFree(d_sizes);
        if (d_err)   cudaFree(d_err);
        out.release_device();
        err_msg = std::string("gpu_elf_index: ") + where + ": " + cudaGetErrorString(ce);
        return false;
    };

    if ((ce = cudaMalloc(&d_offs,  num_objs * sizeof(uint64_t))) != cudaSuccess) return fail("malloc d_offs");
    if ((ce = cudaMalloc(&d_sizes, num_objs * sizeof(uint64_t))) != cudaSuccess) return fail("malloc d_sizes");
    if ((ce = cudaMalloc(&out.d_objs, num_objs * sizeof(GpuObjMeta))) != cudaSuccess) return fail("malloc d_objs");
    if ((ce = cudaMalloc(&d_err, sizeof(uint32_t))) != cudaSuccess) return fail("malloc d_err");

    if ((ce = cudaMemcpy(d_offs,  obj_offsets.data(), num_objs * sizeof(uint64_t), cudaMemcpyHostToDevice)) != cudaSuccess) return fail("H2D d_offs");
    if ((ce = cudaMemcpy(d_sizes, obj_sizes.data(),   num_objs * sizeof(uint64_t), cudaMemcpyHostToDevice)) != cudaSuccess) return fail("H2D d_sizes");
    uint32_t init_err = INVALID_U32;
    if ((ce = cudaMemcpy(d_err, &init_err, sizeof(uint32_t), cudaMemcpyHostToDevice)) != cudaSuccess) return fail("H2D d_err");

    uint32_t blocks_obj = (num_objs + 127u) / 128u;
    k_parse_obj_headers<<<blocks_obj, 128>>>(
        d_obj_blob, (uint64_t)blob_size, d_offs, d_sizes, num_objs, out.d_objs, d_err);
    if ((ce = cudaGetLastError()) != cudaSuccess) return fail("k_parse_obj_headers launch");

    uint32_t h_err = INVALID_U32;
    out.h_objs.resize(num_objs);
    if ((ce = cudaMemcpy(&h_err, d_err, sizeof(uint32_t), cudaMemcpyDeviceToHost)) != cudaSuccess) return fail("D2H d_err");
    if ((ce = cudaMemcpy(out.h_objs.data(), out.d_objs, num_objs * sizeof(GpuObjMeta), cudaMemcpyDeviceToHost)) != cudaSuccess) return fail("D2H d_objs");

    cudaFree(d_offs);  d_offs  = nullptr;
    cudaFree(d_sizes); d_sizes = nullptr;
    cudaFree(d_err);   d_err   = nullptr;

    if (h_err != INVALID_U32) {
        out.release_device();
        err_msg = "invalid or unsupported ELF64 relocatable object at index " + std::to_string(h_err);
        return false;
    }

    // Compute exact prefix bases for flat section, symbol, and reloc arrays
    uint32_t sec_acc = 0, sym_acc = 0, rel_acc = 0;
    for (uint32_t i = 0; i < num_objs; i++) {
        out.h_objs[i].sec_base   = sec_acc;
        out.h_objs[i].sym_base   = sym_acc;
        out.h_objs[i].reloc_base = rel_acc;
        sec_acc += out.h_objs[i].num_secs;
        sym_acc += out.h_objs[i].num_syms;
        rel_acc += out.h_objs[i].num_relocs;
    }
    out.total_secs   = sec_acc;
    out.total_syms   = sym_acc;
    out.total_relocs = rel_acc;

    if ((ce = cudaMemcpy(out.d_objs, out.h_objs.data(), num_objs * sizeof(GpuObjMeta), cudaMemcpyHostToDevice)) != cudaSuccess) {
        return fail("H2D d_objs bases");
    }

    size_t secs_bytes = (sec_acc > 0 ? sec_acc : 1u) * sizeof(GpuInSec);
    size_t syms_bytes = (sym_acc > 0 ? sym_acc : 1u) * sizeof(GpuInSym);
    size_t rels_bytes = (rel_acc > 0 ? rel_acc : 1u) * sizeof(GpuRelocWork);

    if ((ce = cudaMalloc(&out.d_in_secs, secs_bytes)) != cudaSuccess) return fail("malloc d_in_secs");
    if ((ce = cudaMalloc(&out.d_in_syms, syms_bytes)) != cudaSuccess) return fail("malloc d_in_syms");
    if ((ce = cudaMalloc(&out.d_relocs,  rels_bytes)) != cudaSuccess) return fail("malloc d_relocs");

    if (sec_acc > 0) {
        k_index_sections<<<(sec_acc + 255u) / 256u, 256>>>(
            d_obj_blob, out.d_objs, num_objs, sec_acc, out.d_in_secs);
        if ((ce = cudaGetLastError()) != cudaSuccess) return fail("k_index_sections");
    }
    if (sym_acc > 0) {
        k_index_symbols<<<(sym_acc + 255u) / 256u, 256>>>(
            d_obj_blob, out.d_objs, num_objs, sym_acc, out.d_in_syms);
        if ((ce = cudaGetLastError()) != cudaSuccess) return fail("k_index_symbols");
    }
    if (rel_acc > 0) {
        k_index_relocs<<<num_objs, 256>>>(
            d_obj_blob, out.d_objs, num_objs, out.d_relocs);
        if ((ce = cudaGetLastError()) != cudaSuccess) return fail("k_index_relocs");
    }

    out.h_in_secs.resize(sec_acc);
    out.h_in_syms.resize(sym_acc);
    out.h_relocs.resize(rel_acc);

    if (sec_acc > 0 && (ce = cudaMemcpy(out.h_in_secs.data(), out.d_in_secs, sec_acc * sizeof(GpuInSec), cudaMemcpyDeviceToHost)) != cudaSuccess)
        return fail("D2H d_in_secs");
    if (sym_acc > 0 && (ce = cudaMemcpy(out.h_in_syms.data(), out.d_in_syms, sym_acc * sizeof(GpuInSym), cudaMemcpyDeviceToHost)) != cudaSuccess)
        return fail("D2H d_in_syms");
    if (rel_acc > 0 && (ce = cudaMemcpy(out.h_relocs.data(), out.d_relocs, rel_acc * sizeof(GpuRelocWork), cudaMemcpyDeviceToHost)) != cudaSuccess)
        return fail("D2H d_relocs");

    return true;
}

} // namespace gpu_linker
