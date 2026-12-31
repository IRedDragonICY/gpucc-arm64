#pragma once
#include <stdint.h>

// ============================================================
// Single Canonical ELF64 Binary Structures & Constants
// Shared across GPU ELF64 emitter, Host ELF64 merger, and Host Mini-ELF builder
// ============================================================

namespace elf64 {

#pragma pack(push, 1)
struct Ehdr {
    uint8_t  e_ident[16];
    uint16_t e_type;
    uint16_t e_machine;
    uint32_t e_version;
    uint64_t e_entry;
    uint64_t e_phoff;
    uint64_t e_shoff;
    uint32_t e_flags;
    uint16_t e_ehsize;
    uint16_t e_phentsize;
    uint16_t e_phnum;
    uint16_t e_shentsize;
    uint16_t e_shnum;
    uint16_t e_shstrndx;
};

struct Shdr {
    uint32_t sh_name;
    uint32_t sh_type;
    uint64_t sh_flags;
    uint64_t sh_addr;
    uint64_t sh_offset;
    uint64_t sh_size;
    uint32_t sh_link;
    uint32_t sh_info;
    uint64_t sh_addralign;
    uint64_t sh_entsize;
};

struct Sym {
    uint32_t st_name;
    uint8_t  st_info;
    uint8_t  st_other;
    uint16_t st_shndx;
    uint64_t st_value;
    uint64_t st_size;
};

struct Rela {
    uint64_t r_offset;
    uint64_t r_info;
    int64_t  r_addend;
};
#pragma pack(pop)

static constexpr uint32_t SHT_NULL     = 0;
static constexpr uint32_t SHT_PROGBITS = 1;
static constexpr uint32_t SHT_SYMTAB   = 2;
static constexpr uint32_t SHT_STRTAB   = 3;
static constexpr uint32_t SHT_RELA     = 4;
static constexpr uint32_t SHT_NOBITS   = 8;

static constexpr uint64_t SHF_WRITE     = 0x1;
static constexpr uint64_t SHF_ALLOC     = 0x2;
static constexpr uint64_t SHF_EXECINSTR = 0x4;
static constexpr uint64_t SHF_INFO_LINK = 0x40;
static constexpr uint64_t SHF_TLS       = 0x400;

static constexpr uint16_t SHN_UNDEF     = 0;
static constexpr uint16_t SHN_LORESERVE = 0xff00;

static constexpr uint8_t  STB_LOCAL   = 0;
static constexpr uint8_t  STB_GLOBAL  = 1;
static constexpr uint8_t  STB_WEAK    = 2;

static constexpr uint8_t  STT_NOTYPE  = 0;
static constexpr uint8_t  STT_OBJECT  = 1;
static constexpr uint8_t  STT_FUNC    = 2;
static constexpr uint8_t  STT_SECTION = 3;
static constexpr uint8_t  STT_TLS     = 6;

static constexpr uint16_t ET_REL    = 1;
static constexpr uint16_t EM_X86_64 = 62;

} // namespace elf64

// Base section indices emitted by GPU ELF64 emitter (custom sections sit at 5 .. 5+nc-1)
enum ElfSecIdx : uint16_t {
    ELF_SHN_UNDEF  = 0,
    ELF_SEC_TEXT   = 1,
    ELF_SEC_RODATA = 2,
    ELF_SEC_DATA   = 3,
    ELF_SEC_BSS    = 4,
};

struct ElfOutputDesc {
    uint32_t out_off;           // byte offset in d_elf_buf (always 16B aligned!)
    uint32_t out_size;          // exact byte length of this TU's .o file (multiple of 16B!)
    uint32_t text_size;
    uint32_t text_reloc_count;
    uint32_t data_reloc_count;
    uint32_t sym_local_cnt;     // 5 + nc + STB_LOCAL symbols
    uint32_t sym_total_cnt;     // total ELF64 symbols
    uint32_t strtab_size;       // exact .strtab byte size
    uint32_t text_off;          // offset of .text within TU's ELF buffer
    uint32_t relat_off;         // offset of .rela.text within TU's ELF buffer
    uint32_t has_cust_exec;     // non-zero if TU has functions in custom sections
    uint32_t pad;
};
