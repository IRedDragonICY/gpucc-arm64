#pragma once
#include "core/types.hpp"
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

struct CliOpts {
    std::vector<std::string> inputs;
    std::vector<std::string> link_inputs;
    std::vector<std::string> link_flags;
    std::vector<std::string> inc_dirs;
    std::vector<std::string> defines;
    std::vector<std::string> force_includes;
    std::string out_file;
    std::string out_dir;
    std::string emit_archive;
    std::string builtin_inc;
    uint32_t batch_size = 96;
    bool profile = false;
    bool compile_only = false;
    bool nostdinc = false;
    bool is_c11 = true;
    bool show_help = false;
    bool dump_pp = false;
    bool dump_tokens = false;
    bool dump_ir = false;
    bool verify_ir = false;
    bool verify_elf = false;
    bool verify_braces = false;
    uint32_t compile_flags = CF_STD_C17;

    CliOpts();
};

std::string resolve_builtin_inc();
std::string fast_stem(const std::string& p);
void make_obj_names(
    const std::string& src, const std::string& out_dir,
    uint32_t idx, bool has_dup_stem,
    std::string& out_full, std::string& out_rel);
bool has_suffix(const std::string& s, const char* suf);
void print_usage(FILE* fp);
bool parse_cli_opts(int argc, char** argv, CliOpts& opt);
