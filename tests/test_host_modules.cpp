#include "core/elf_format.hpp"
#include "driver/cli.hpp"
#include "host/asm/att_encoder.hpp"
#include "host/asm/mini_elf_builder.hpp"
#include "host/elf/ar_writer.hpp"
#include "host/elf/elf_merge.hpp"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <unistd.h>
#include <vector>

#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        return 1; \
    } \
} while (0)

static int test_mini_elf_and_att_encoder() {
    using namespace host_mini_asm;
    MiniElfBuilder elf;
    uint32_t text_idx = elf.get_or_add_sec(".text", elf64::SHF_ALLOC | elf64::SHF_EXECINSTR, 16);
    HostX64Enc enc(elf.secs[text_idx].data, elf.secs[text_idx].relocs);
    MiniFuncAsmCtx fctx;

    const char* snippet =
        "pushq %rbp\n"
        "movq %rsp, %rbp\n"
        "movl $42, %eax\n"
        "popq %rbp\n"
        "ret\n";
    CHECK(match_or_emit_inline_asm(snippet, false, text_idx, &enc, &elf, &fctx));
    CHECK(match_or_emit_inline_asm(snippet, true,  text_idx, &enc, &elf, &fctx));
    CHECK(elf.secs[text_idx].data.size() >= 8);

    elf.define_func_sym("answer", LINK_EXTERN, 0, text_idx, 0, elf.secs[text_idx].data.size());

    std::vector<uint8_t> obj;
    elf.emit_elf(obj);
    CHECK(obj.size() >= sizeof(elf64::Ehdr));
    const auto* eh = reinterpret_cast<const elf64::Ehdr*>(obj.data());
    CHECK(memcmp(eh->e_ident, "\x7f""ELF", 4) == 0);
    CHECK(eh->e_type == elf64::ET_REL);
    CHECK(eh->e_machine == elf64::EM_X86_64);
    CHECK(eh->e_shnum >= 4);
    return 0;
}

static int test_elf_merge() {
    using namespace host_mini_asm;
    auto make_obj = [](const char* fn_name, uint8_t ret_imm) {
        MiniElfBuilder elf;
        uint32_t text_idx = elf.get_or_add_sec(".text", elf64::SHF_ALLOC | elf64::SHF_EXECINSTR, 16);
        HostX64Enc enc(elf.secs[text_idx].data, elf.secs[text_idx].relocs);
        enc.mov_ri64(RAX, ret_imm);
        enc.ret();
        elf.define_func_sym(fn_name, LINK_EXTERN, 0, text_idx, 0, elf.secs[text_idx].data.size());
        std::vector<uint8_t> out;
        elf.emit_elf(out);
        return out;
    };

    auto obj_a = make_obj("func_a", 7);
    auto obj_b = make_obj("func_b", 13);

    std::vector<uint8_t> merged;
    CHECK(host_elf::merge_elf64_objs(obj_a.data(), obj_a.size(), obj_b.data(), obj_b.size(), merged));
    CHECK(merged.size() >= sizeof(elf64::Ehdr));

    const auto* eh = reinterpret_cast<const elf64::Ehdr*>(merged.data());
    CHECK(memcmp(eh->e_ident, "\x7f""ELF", 4) == 0);
    CHECK(eh->e_type == elf64::ET_REL);

    // Verify both func_a and func_b exist in the merged symtab
    const auto* sh = reinterpret_cast<const elf64::Shdr*>(merged.data() + eh->e_shoff);
    bool found_a = false, found_b = false;
    for (uint16_t i = 0; i < eh->e_shnum; i++) {
        if (sh[i].sh_type == elf64::SHT_SYMTAB) {
            const auto* strtab = reinterpret_cast<const char*>(merged.data() + sh[sh[i].sh_link].sh_offset);
            const auto* syms = reinterpret_cast<const elf64::Sym*>(merged.data() + sh[i].sh_offset);
            size_t n = sh[i].sh_size / sizeof(elf64::Sym);
            for (size_t s = 0; s < n; s++) {
                const char* nm = strtab + syms[s].st_name;
                if (strcmp(nm, "func_a") == 0 && syms[s].st_shndx != elf64::SHN_UNDEF) found_a = true;
                if (strcmp(nm, "func_b") == 0 && syms[s].st_shndx != elf64::SHN_UNDEF) found_b = true;
            }
        }
    }
    CHECK(found_a && found_b);
    return 0;
}

static int test_ar_writer() {
    std::string tmp_path = "/tmp/gpucc_test_ar_" + std::to_string(getpid()) + ".a";
    std::vector<uint8_t> m1 = {'A', 'B', 'C'};
    std::vector<uint8_t> m2 = {'1', '2', '3', '4'};
    std::vector<std::string> names = {"short.o", "very_long_member_filename_exceeding_sixteen_bytes.o"};
    std::vector<const uint8_t*> ptrs = {m1.data(), m2.data()};
    std::vector<size_t> sizes = {m1.size(), m2.size()};

    CHECK(write_gnu_ar_archive(tmp_path, names, ptrs, sizes, false));

    std::ifstream ifs(tmp_path, std::ios::binary);
    CHECK(ifs.good());
    std::string data((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
    unlink(tmp_path.c_str());

    CHECK(data.size() > 8);
    CHECK(data.compare(0, 8, "!<arch>\n") == 0);
    CHECK(data.find("short.o/") != std::string::npos);
    CHECK(data.find("very_long_member_filename_exceeding_sixteen_bytes.o/") != std::string::npos);
    return 0;
}

static int test_cli_parser() {
    const char* argv_c[] = {
        "gpucc", "--arch=D", "--profile", "-I/tmp/inc", "-DFOO=1",
        "-funsigned-char", "-mcmodel=kernel", "-mno-sse", "-c", "foo.c", "-o", "foo.o"
    };
    int argc = (int)(sizeof(argv_c) / sizeof(argv_c[0]));
    std::vector<char*> argv(argc);
    for (int i = 0; i < argc; i++) argv[i] = const_cast<char*>(argv_c[i]);

    CliOpts opt;
    CHECK(parse_cli_opts(argc, argv.data(), opt));
    CHECK(opt.profile);
    CHECK(opt.compile_only);
    CHECK(opt.out_file == "foo.o");
    CHECK(opt.inputs.size() == 1 && opt.inputs[0] == "foo.c");
    CHECK((opt.compile_flags & CF_UNSIGNED_CHAR) != 0);
    CHECK((opt.compile_flags & CF_KERNEL_MODEL) != 0);
    CHECK((opt.compile_flags & CF_NO_SSE) != 0);
    CHECK(fast_stem("/a/b/hello.c") == "hello");
    return 0;
}

int main() {
    if (test_mini_elf_and_att_encoder() != 0) return 1;
    if (test_elf_merge() != 0) return 1;
    if (test_ar_writer() != 0) return 1;
    if (test_cli_parser() != 0) return 1;
    printf("ALL HOST MODULE UNIT TESTS PASSED!\n");
    return 0;
}
