#include "driver/cli.hpp"
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <unistd.h>

CliOpts::CliOpts() : builtin_inc(resolve_builtin_inc()) {}

std::string resolve_builtin_inc() {
    if (const char* env_inc = getenv("GPUCC_INCLUDE_DIR")) {
        if (env_inc[0] && std::filesystem::is_directory(env_inc)) return env_inc;
    }
    char exe[4096];
    ssize_t n = ::readlink("/proc/self/exe", exe, sizeof(exe) - 1);
    if (n > 0) {
        exe[n] = '\0';
        std::filesystem::path dir = std::filesystem::path(exe).parent_path();
        std::error_code ec;
        if (std::filesystem::is_directory(dir / ".." / "include", ec)) {
            return std::filesystem::weakly_canonical(dir / ".." / "include", ec).string();
        }
        if (std::filesystem::is_directory(dir / "include", ec)) {
            return (dir / "include").string();
        }
    }
    return "include";
}

std::string fast_stem(const std::string& p) {
    size_t slash = p.find_last_of('/');
    size_t start = (slash == std::string::npos) ? 0 : (slash + 1);
    size_t dot = p.find_last_of('.');
    if (dot != std::string::npos && dot > start) {
        return p.substr(start, dot - start);
    }
    return p.substr(start);
}

void make_obj_names(
    const std::string& src, const std::string& out_dir,
    uint32_t idx, bool has_dup_stem,
    std::string& out_full, std::string& out_rel)
{
    std::string stem = fast_stem(src);
    if (has_dup_stem) {
        char buf[32];
        snprintf(buf, sizeof(buf), "%04u_", idx);
        out_rel = std::string(buf) + stem + ".o";
    } else {
        out_rel = stem + ".o";
    }
    if (!out_dir.empty()) {
        out_full.reserve(out_dir.size() + 1 + out_rel.size());
        out_full = out_dir;
        if (out_full.back() != '/') out_full.push_back('/');
        out_full.append(out_rel);
    } else {
        size_t slash = src.find_last_of('/');
        size_t dot = src.find_last_of('.');
        if (dot != std::string::npos && (slash == std::string::npos || dot > slash)) {
            out_full = src.substr(0, dot) + ".o";
        } else {
            out_full = src + ".o";
        }
    }
}

bool has_suffix(const std::string& s, const char* suf) {
    size_t n = strlen(suf);
    return s.size() >= n && s.compare(s.size() - n, n, suf) == 0;
}

void print_usage(FILE* fp) {
    fprintf(fp,
        "Usage: gpucc [options] file1.c [file2.c ...] [@filelist.txt]\n"
        "\n"
        "Common options:\n"
        "  -o <file>              Output executable (or object file with -c)\n"
        "  -c                     Compile to .o object file(s) without linking\n"
        "  --outdir <dir>         Write compiled .o files into <dir>\n"
        "  --emit-archive <a.a>   Write compiled objects directly to a GNU ar archive\n"
        "  -I<dir>, -isystem <d>  Add header search path\n"
        "  -D<name[=val]>         Define preprocessor macro\n"
        "  -include <header>      Force-include header before compilation\n"
        "  -l<lib>, -L<dir>       Pass library / search path to linker\n"
        "  --profile              Print per-stage GPU pipeline timings\n"
        "  -E, --dump-pp          Preprocess only and dump preprocessed source\n"
        "  --dump-tokens          Run frontend and dump token stream + brace matching\n"
        "  --dump-ir              Dump optimized per-function micro-op IR\n"
        "  --verify               Enable frontend brace, IR, and ELF64 verification\n"
        "  --verify-ir            Verify micro-op IR invariants\n"
        "  --verify-elf           Verify emitted ELF64 object file invariants\n"
        "  -h, --help             Show this help message\n"
        "\n"
        "Advanced & daemon options:\n"
        "  --batch-size <N>       Max translation units per GPU wave (default: 96)\n"
        "  --daemon               Run persistent GPU compiler daemon\n"
        "  --client               Compile via resident daemon (or set GPUCC_DAEMON=1)\n"
        "  --daemon-stop          Stop running daemon\n"
        "  --daemon-sock <path>   Custom Unix socket path for daemon\n"
        "  --timeout-ms <N>       Client socket timeout in ms (default: 30000, 0=none)\n"
    );
}

bool parse_cli_opts(int argc, char** argv, CliOpts& opt) {
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "-h" || a == "--help") { opt.show_help = true; return false; }
        if (a == "--client" || a == "--daemon" || a == "--daemon-stop") continue;
        if (a == "--daemon-sock" && i + 1 < argc) { i++; continue; }
        if (a == "--timeout-ms" && i + 1 < argc) { i++; continue; }
        if (a.rfind("--timeout-ms=", 0) == 0) continue;
        if (a == "-c") { opt.compile_only = true; }
        else if (a == "-E" || a == "--dump-pp") { opt.dump_pp = true; }
        else if (a == "--dump-tokens") { opt.dump_tokens = true; }
        else if (a == "--dump-ir") { opt.dump_ir = true; }
        else if (a == "--verify-ir") { opt.verify_ir = true; }
        else if (a == "--verify-elf") { opt.verify_elf = true; }
        else if (a == "--verify") { opt.verify_ir = true; opt.verify_elf = true; opt.verify_braces = true; }
        else if (a == "-nostdinc") { opt.nostdinc = true; }
        else if (a == "-o" && i + 1 < argc) { opt.out_file = argv[++i]; }
        else if (a == "--outdir" && i + 1 < argc) { opt.out_dir = argv[++i]; }
        else if (a == "--emit-archive" && i + 1 < argc) { opt.emit_archive = argv[++i]; }
        else if (a == "--batch-size" && i + 1 < argc) { opt.batch_size = (uint32_t)atoi(argv[++i]); if (opt.batch_size < 1) opt.batch_size = 1; }
        else if (a == "--profile") { opt.profile = true; }
        else if (a == "--arch=D" || a == "--arch=d") { /* default IR pipeline */ }
        else if (a.rfind("--arch=", 0) == 0) {
            fprintf(stderr, "gpucc: legacy backend '%s' has been removed; only the default Arch D IR pipeline is supported.\n", a.c_str());
            return false;
        }
        else if (a == "-I" && i + 1 < argc) { opt.inc_dirs.push_back(argv[++i]); }
        else if (a.rfind("-I", 0) == 0) { opt.inc_dirs.push_back(a.substr(2)); }
        else if (a == "-isystem" && i + 1 < argc) { opt.inc_dirs.push_back(argv[++i]); }
        else if (a == "-D" && i + 1 < argc) { opt.defines.push_back(argv[++i]); }
        else if (a.rfind("-D", 0) == 0) { opt.defines.push_back(a.substr(2)); }
        else if ((a == "-include" || a == "-imacros") && i + 1 < argc) { opt.force_includes.push_back(argv[++i]); }
        else if (a == "-mcmodel=kernel" || a == "-fno-PIE" || a == "-fno-pie") { opt.compile_flags |= CF_KERNEL_MODEL; }
        else if (a == "-mno-sse" || a == "-mno-sse2") { opt.compile_flags |= CF_NO_SSE; }
        else if (a == "-funsigned-char") { opt.compile_flags |= CF_UNSIGNED_CHAR; }
        else if (a == "-fsigned-char") { opt.compile_flags &= ~CF_UNSIGNED_CHAR; }
        else if (a == "-fsyntax-only") { opt.compile_flags |= CF_SYNTAX_ONLY; }
        else if (a == "-pedantic-errors") { opt.compile_flags |= CF_PEDANTIC_ERRORS; }
        else if (a == "-Werror") { opt.compile_flags |= CF_WERROR; }
        else if (a == "-Wno-error") { opt.compile_flags &= ~CF_WERROR; }
        else if (a == "-ansi" ||
                 a == "-std=c89" || a == "-std=c90" ||
                 a == "-std=iso9899:1990" || a == "-std=iso9899:199409") {
            opt.compile_flags = (opt.compile_flags & ~CF_STD_MASK) | CF_STRICT_C99 | CF_STD_C89;
            opt.is_c11 = false;
        }
        else if (a == "-std=gnu89" || a == "-std=gnu90") {
            opt.compile_flags = (opt.compile_flags & ~(CF_STD_MASK | CF_STRICT_C99)) | CF_STD_C89;
            opt.is_c11 = false;
        }
        else if (a == "-std=c99" || a == "-std=iso9899:1999") {
            opt.compile_flags = (opt.compile_flags & ~CF_STD_MASK) | CF_STRICT_C99;
            opt.is_c11 = false;
        }
        else if (a == "-std=gnu99") {
            opt.compile_flags &= ~(CF_STD_MASK | CF_STRICT_C99);
            opt.is_c11 = false;
        }
        else if (a == "-std=c11" || a == "-std=iso9899:2011") {
            opt.compile_flags = (opt.compile_flags & ~CF_STD_MASK) | CF_STRICT_C99 | CF_STD_C11;
            opt.is_c11 = true;
        }
        else if (a == "-std=gnu11") {
            opt.compile_flags = (opt.compile_flags & ~(CF_STD_MASK | CF_STRICT_C99)) | CF_STD_C11;
            opt.is_c11 = true;
        }
        else if (a == "-std=c17" || a == "-std=c18" ||
                 a == "-std=iso9899:2017" || a == "-std=iso9899:2018") {
            opt.compile_flags = (opt.compile_flags & ~CF_STD_MASK) | CF_STRICT_C99 | CF_STD_C17;
            opt.is_c11 = true;
        }
        else if (a == "-std=gnu17" || a == "-std=gnu18") {
            opt.compile_flags = (opt.compile_flags & ~(CF_STD_MASK | CF_STRICT_C99)) | CF_STD_C17;
            opt.is_c11 = true;
        }
        else if (a == "-std=c23" || a == "-std=c2x" || a == "-std=iso9899:2024") {
            opt.compile_flags = (opt.compile_flags & ~CF_STD_MASK) | CF_STRICT_C99 | CF_STD_C23;
            opt.is_c11 = true;
        }
        else if (a == "-std=gnu23" || a == "-std=gnu2x") {
            opt.compile_flags = (opt.compile_flags & ~(CF_STD_MASK | CF_STRICT_C99)) | CF_STD_C23;
            opt.is_c11 = true;
        }
        else if (a.rfind("-std=gnu", 0) == 0) {
            opt.compile_flags = (opt.compile_flags & ~(CF_STD_MASK | CF_STRICT_C99)) | CF_STD_C17;
            opt.is_c11 = true;
        }
        else if (a == "-pthread") {
            opt.link_flags.push_back(a);
            opt.defines.push_back("_REENTRANT=1");
        }
        else if ((a == "-l" || a == "-L") && i + 1 < argc) { opt.link_flags.push_back(a + argv[++i]); }
        else if (a.rfind("-l", 0) == 0 || a.rfind("-L", 0) == 0 || a.rfind("-Wl,", 0) == 0 ||
                 a == "-static" || a == "-shared" || a == "-rdynamic") {
            opt.link_flags.push_back(a);
        }
        else if ((a == "-MF" || a == "-MT" || a == "-MQ" || a == "-x") && i + 1 < argc) { i++; }
        else if (a.size() > 1 && a[0] == '@') {
            std::ifstream ifs(a.substr(1));
            std::string line;
            while (std::getline(ifs, line)) {
                while (!line.empty() && (line.back() == '\r' || line.back() == '\n' || line.back() == ' ')) line.pop_back();
                if (!line.empty()) opt.inputs.push_back(line);
            }
        } else if (a[0] == '-') {
            // Accept standard GCC/Clang flags cleanly
        } else if (has_suffix(a, ".o") || has_suffix(a, ".a") || has_suffix(a, ".so")) {
            opt.link_inputs.push_back(a);
        } else {
            opt.inputs.push_back(a);
        }
    }
    return !opt.inputs.empty();
}
