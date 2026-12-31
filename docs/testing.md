# Testing, Fuzzing & Conformance Verification

`gpucc` uses a 7-layer testing architecture natively covering **C99, C11, C17 (default `-std=gnu17`), C23, and GPU-native ELF64 linking**:
1. Pure-host C++ unit tests compiled under ASan + UBSan (`test_host_modules`: CLI standard matrix, IR verifier including C11 atomics & TLS opcodes, ELF64 verifier, Mini-GAS encoder, archive writer),
2. Stage-isolated IR/token/preprocessor/objdump FileCheck-lite snapshots (`14` snapshots),
3. Multi-standard ISO C99/C11/C17/C23 conformance & 5-mode equivalence (`1,823` total tests across `existing`, `snapshots`, `44` preprocessor tests, `219` `c-testsuite` tests, `64` dedicated C11/C17/C23 feature tests in `tests/c11_c23/`, and `1,479` curated UB-free GCC `gcc.c-torture/execute` tests),
4. Bidirectional System V AMD64 cross-compiler ABI fuzzing (`36` curated static triplets = `72` directional links covering C99 + C11 `_Alignas(16)`/`_Alignas(32)`, nested anonymous structs/unions + bitfields, C23 fixed-underlying-type enums, and cross-TU `_Atomic` scalars/8B-structs/`bool`/`nullptr_t`, plus random `--std {c99,c11,c17,c2x}` generation),
5. Multi-standard UB-free Csmith + Clang UBSan/ASan differential fuzzing + 4-gate `cvise` reducer (`--std {c99,c11,c17,c23,gnu99,gnu11,gnu17,gnu23}`),
6. Source-mapped `file:line:col` negative diagnostics (`159` negative C99/C11/C23 tests + `8` zero-false-positive valid guards + `159` multi-TU batch isolation pairs), `16`-strategy C99/C11/C23 adversarial malformed-input mutation fuzzing, CUDA `compute-sanitizer` kernel audits, and `5` real-world upstream benchmark test suites,
7. **GPU-Native ELF64 Linker Conformance & `<500ms` Full-Kernel Compile+Link Verification** (`42` multi-file linker tests across relocations, symbols/archives, dynamic `libc`/`-lm`/`-pthread`/`-static`/`-nostdlib`, linker scripts, and negative linker diagnostics + end-to-end Linux 6.12.6 UP/SMP compile+link+QEMU boot benchmark harness).

---

## Quickstart

```bash
# Build gpucc, gpucc-client, and test_host_modules
cmake -B build && cmake --build build -j$(nproc)

# Run the fast PR CTest suite (~30-45s: host modules, torture suites, regressions,
# 14 snapshots, 44 PP tests, 219 c-testsuite, 64 C11/C17/C23 conformance tests,
# 36 Cross-ABI cases / 72 links, and 159 file:line:col diagnostic gates)
ctest --test-dir build --output-on-failure

# Run the thorough suite (full 1,823-test conformance + Csmith + 5 upstream benchmarks + compute-sanitizer)
cmake --build build --target check-thorough
```

---

## Language Standards, Inspection, Verification & Anti-Deadlock Flags

`gpucc` and `gpucc-client` default to **`-std=gnu17`** (`__STDC_VERSION__ == 201710L`) and expose standard selection, stage-inspection, and safety flags for automated testing:

| Flag / Env Var | Description |
|---|---|
| `-std=c89` / `c99` / `c11` / `c17` / `c23` (`c2x`) | Strict ISO C standard mode (`CF_STRICT_C99` + corresponding `__STDC_VERSION__` & keyword set) |
| `-std=gnu89` / `gnu99` / `gnu11` / `gnu17` / `gnu23` | GNU-extended C standard mode (`-std=gnu17` is the default) |
| `-pthread` | Define `_REENTRANT=1` during preprocessing and link `-pthread` (for C11 `_Atomic` / `_Thread_local` multi-threaded tests) |
| `-E`, `--dump-pp` | Run GPU preprocessor only and print preprocessed C source (`stdout` or `-o <file>`) |
| `--dump-tokens` | Dump GPU lexer token stream and structural brace-match invariants |
| `--dump-ir` | Dump post-regalloc 16-byte `IrOp` micro-ops per compiled function |
| `--verify-ir` | Validate `IrFuncMeta` arena bounds, opcodes (including `IR_MFENCE`, `IR_XCHG_MR`, `IR_LOCK_XADD_MR`, `IR_LOCK_CMPXCHG_MR`, `IR_LEA_TLS`), widths, and local jump targets |
| `--verify-elf` | Validate emitted ELF64 headers, section bounds, symbol table (including `STT_TLS` / `SHF_TLS`), and relocations (`R_X86_64_TPOFF32`, `R_X86_64_GOTTPOFF`) |
| `--verify` / `GPUCC_VERIFY=1` | Enable brace-match, `--verify-ir`, and `--verify-elf` structural checks |
| `-fsyntax-only` | Run preprocessor, lexer, decl, and semantic/type checks without emitting ELF or linking |
| `-pedantic-errors` | Enforce strict ISO C constraints (promoting GNU extensions to hard errors) |
| `-Werror` / `-Wno-error` | Promote compiler warnings to hard errors |
| `--timeout-ms <N>` / `GPUCC_TIMEOUT_MS` | Socket deadline for `gpucc-client` (default `30000` ms); auto-`SIGKILL`s wedged daemon PID and exits `124` |

---

## Test Harnesses (`scripts/`)

1. **Master Conformance, Preprocessor, Snapshots & 5-Mode Equivalence (`scripts/run_tests.py`, `scripts/run_conformance.py`)**
   ```bash
   # Run all 64 C11/C17/C23 conformance tests (honoring per-file // FLAGS: and // EXTRA_SOURCES:)
   python3 scripts/run_tests.py --compiler gpucc-client --suite c11-c23 --jobs 8 --verify

   # Run all 1,823 tests (including c11-c23) gated against the GNU-extension XFAIL manifest
   python3 scripts/run_tests.py --compiler gpucc-client --suite all --jobs 8 --verify \
       --xfail tests/xfail/gpucc_phase1.txt

   # Run existing suites across a multi-standard matrix (--std c99 / c11 / c17 / gnu23)
   python3 scripts/run_tests.py --compiler gpucc-client --suite c-testsuite --std c23 --jobs 8 --verify

   # 5-mode equivalence oracle (cold vs daemon vs Multi-PCH batch vs NO_PCH vs LEAN) on C11/C23 & C99
   python3 scripts/run_tests.py --compiler gpucc --suite c11-c23 --verify --check-equivalence
   python3 scripts/run_tests.py --compiler gpucc --suite c-testsuite --limit 80 --verify --check-equivalence
   ```
2. **Bidirectional System V AMD64 Cross-ABI Fuzzer (`scripts/fuzz_abi.py`, `tests/abi/`)**
   ```bash
   # Run all 36 curated static ABI triplets (72 directional links, including C11 _Alignas(16/32),
   # nested anonymous structs/unions + bitfields, C23 fixed-underlying-type enums, and _Atomic/bool/nullptr_t)
   python3 scripts/fuzz_abi.py --static-suite --compiler gpucc-client --jobs 8 --verify

   # Random bidirectional Cross-ABI fuzzing across C99, C11, or C23 (--std c99 / c11 / c17 / c2x)
   python3 scripts/fuzz_abi.py --seeds 200 --std c2x --compiler gpucc-client --jobs 16 --verify
   ```
3. **Multi-Standard Csmith Differential Fuzzer + 4-Gate `cvise` Reducer (`scripts/fuzz_csmith.py`)**
   ```bash
   # Differential fuzzing against Clang UBSan+ASan under C99, C11, C17, or C23
   python3 scripts/fuzz_csmith.py --profile c99-full --std c17 --seeds 150 --compiler gpucc-client --jobs 16 --verify
   python3 scripts/fuzz_csmith.py --profile c99-full --std c23 --seeds 150 --compiler gpucc-client --jobs 16 --verify
   python3 scripts/fuzz_csmith.py --compiler gpucc-client --std c23 --verify --reduce-file /path/to/failing_seed.c
   ```
4. **Upstream Real-World Functional Test Suites (`scripts/run_benchmark_tests.py`)**
   ```bash
   # Compiles & runs verification suites for zlib, Lua 5.4, SQLite 3.47, mbedTLS 2.28, and zstd 1.5
   python3 scripts/run_benchmark_tests.py --compiler gpucc-client --bench all --verify
   ```
5. **Source-Mapped `file:line:col` Diagnostics & Adversarial Malformed-Input Fuzzer (`scripts/run_diag_tests.py`, `scripts/fuzz_malformed.py`)**
   ```bash
   # Verify all 159 negative C99/C11/C23 diagnostic tests (exact file:line:col + error regex, 0 XFAILs)
   python3 scripts/run_diag_tests.py --compiler gpucc-client --level diagnostic --require-col --jobs 8

   # Verify all 8 positive zero-false-positive guards & 159 multi-TU batch isolation tests
   python3 scripts/run_diag_tests.py --compiler gpucc-client --check-valid-guards --jobs 8
   python3 scripts/run_diag_tests.py --compiler gpucc-client --batch-check --jobs 8

   # 16-strategy C99/C11/C23 adversarial malformed-input fuzzer (cycles C99/C11/C17/C23 + daemon canary)
   python3 scripts/fuzz_malformed.py --compiler gpucc-client --std auto --seeds 400 --batch-wave 8
   ```
6. **CUDA Kernel Sanitizer Runner (`scripts/run_compute_sanitizer.py`)**
   ```bash
   # Automatically sets GPUCC_CLEAN_EXIT=1 and runs standalone gpucc under NVIDIA compute-sanitizer
   python3 scripts/run_compute_sanitizer.py --tool memcheck --extra-gpucc-arg=--verify --check-exit-code yes tests/c99_torture.c
   python3 scripts/run_compute_sanitizer.py --tool initcheck --extra-gpucc-arg=--verify --check-exit-code yes tests/c99_torture.c
   python3 scripts/run_compute_sanitizer.py --tool racecheck --batch --extra-gpucc-arg=--verify --extra-gpucc-arg=-std=c11 \
       --check-exit-code yes tests/c11_c23/25_c11_atomic_basic_ops.c tests/c11_c23/33_c11_thread_local_basic.c
   ```

---

## Layer 7: GPU-Native ELF64 Linker & Full-Kernel Verification

Layer 7 validates both **ELF64 linker correctness** (`tests/linker/`, `scripts/run_linker_tests.py`) and **end-to-end `<500ms` full-kernel compile + GPU link + QEMU boot performance** (`scripts/bench_kernel_link.py`).

### 1. GPU Linker Conformance, Relocation, Linker-Script & Diagnostic Suite (`scripts/run_linker_tests.py`)

`tests/linker/` contains **42 self-contained multi-file linker test cases** organized into 5 categories, 100% golden-verified against `gcc` + GNU `ld` and `clang` + GNU `ld`:

| Category | Count | Coverage |
|---|---|---|
| `relocs/` | 9 | Cross-TU `R_X86_64_PC32`/`PLT32` (including `>512KB` large offsets), `R_X86_64_64` pointer tables & positive/negative addends, `R_X86_64_32`/`32S` (`-fno-pie` & `-mcmodel=kernel`), cross-compiler `GOTPCREL`/`GOTPCRELX`/`REX_GOTPCRELX` (`gcc -fPIC -fno-plt` + target `-c`), and `_Thread_local` `.tdata`/`.tbss` (single-thread & 4-thread `pthread_create`) |
| `symbols_archives/` | 10 | `STB_WEAK` function & variable overrides, weak undefined symbols resolving to `0`, `SHN_COMMON` tentative merge + alignment upgrade (`-fcommon`), `STB_LOCAL` static isolation, `__attribute__((alias(...)))`, GNU `ar` lazy extraction (`!<arch>`), thin archives (`ar cDPrsT`, `!<thin>`), `--whole-archive`/`--no-whole-archive` constructors, and circular `--start-group`/`--end-group` archives |
| `dynamic_libc/` | 6 | Dynamic `libc` (`printf`, `fprintf(stdout/stderr)` `R_X86_64_COPY`, `malloc`/`free`, `qsort` callback), `-lm`, `-pthread` + `<stdatomic.h>`, freestanding `-nostdlib` `_start` raw Linux `exit_group(42)` syscall, `-static` `libc.a` linking, and link-only `.o` mode (0 `.c` files) |
| `scripts/` | 9 | Custom `.lds` (`ENTRY`, `SECTIONS`, `. = 0x400000`, `ALIGN`, boundary symbols), auto-synthesized `__start_<sec>`/`__stop_<sec>` across 3 TUs, `KEEP(*(SORT(___ksymtab+*)))`, `PROVIDE()`, `AT(...)` physical LMA != virtual VMA (`LOADADDR`/`ADDR`/`SIZEOF`/`ABSOLUTE` verified via `readelf -l`), `/DISCARD/` (verified via `readelf -S`), `_Alignas(64)`/`_Alignas(4096)` over-aligned sections, expression arithmetic/`DEFINED()`, and wildcard section ordering |
| `diagnostics/` | 8 | Negative linker error tests: undefined symbol, multiply-defined strong function/variable, linker script `ASSERT(0, ...)`, missing `-l` library, missing `.o` file, and truncated/corrupt `.o` & `.a` files (verifying clean non-zero exit with zero segfaults or CUDA crashes) |

Passing `--verify-elf` enforces structural ELF64 invariants on every output binary: valid ELF64/x86-64 headers, `PT_LOAD` page alignment (`p_offset % p_align == p_vaddr % p_align`), non-overlapping `PT_LOAD` ranges, `e_entry` inside an executable `PT_LOAD` segment, non-executable `PT_GNU_STACK`, and zero unexpected leftover static `SHT_RELA` sections.

```bash
# Golden reference verification (100% pass against gcc + GNU ld and clang + GNU ld)
python3 scripts/run_linker_tests.py --compiler gcc --verify-elf --jobs 8
python3 scripts/run_linker_tests.py --compiler clang --verify-elf --jobs 8

# Test gpucc / gpucc-client with GPU-native ELF64 linker (--gpu-ld)
python3 scripts/run_linker_tests.py --compiler gpucc-client --linker-flag=--gpu-ld --verify-elf --jobs 8

# Test host-ld fallback baseline, filter by category, or emit JSON report
python3 scripts/run_linker_tests.py --compiler gpucc-client --linker-flag=--host-ld --verify-elf \
    --category relocs,symbols_archives --json-out /tmp/linker_report.json
```

### 2. End-to-End `<500ms` Linux 6.12.6 SMP Compile + GPU Link + QEMU Boot Benchmark (`scripts/bench_kernel_link.py`)

Benchmarks cold-start (`gpucc`) and warm-daemon (`gpucc-client`) end-to-end compile + link wall time (best & median of `N` repeats) across multi-TU user-space targets (`zlib`, `lua`, `sqlite`) and both Linux 6.12.6 kernels (`linux_boot_695` UP & `linux_boot_ext_1648` 1,473-C + 23-`.S` SMP), strictly inside an isolated `/tmp/gpucc_klink_bench_<pid>/` workspace (never mutating `/tmp/linux-boot*`). Validates `vmlinux` via `readelf -h -l` and boots `bzImage` live in `qemu-system-x86_64 -smp 2` (asserting `GPUCC_VM_BOOT_OK`, `NET_PING_OK`, and absence of `Bad page map`).

```bash
# Dry-run: validate all paths, non-C .S object lists, linker scripts, initramfs, and QEMU commands
python3 scripts/bench_kernel_link.py --dry-run --mode all --targets all

# Single-command GPU compile + in-VRAM GPU link (<500ms budget PASS/FAIL gate) + live QEMU -smp 2 boot
python3 scripts/bench_kernel_link.py --mode gpu-single-cmd --targets linux_boot_ext_1648 \
    --repeats 3 --budget-ms 500 --json-out /tmp/kernel_gpu_link_bench.json

# Compare all three modes side-by-side: gpu-single-cmd vs gpu-compile-host-ld vs gcc-baseline
python3 scripts/bench_kernel_link.py --mode all --targets all --repeats 3 \
    --json-out /tmp/kernel_link_comparison.json
```
