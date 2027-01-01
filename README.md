<p align="center">
  <img src="assets/banner.png" alt="gpucc — compiling C at shader speed" width="100%">
</p>

<p align="center">
  <strong>An experimental C99 / GNU-C compiler that runs its entire pipeline on an NVIDIA GPU — forked for AArch64 / AOSP, Ninja + ccache, and GPU <code>-O1/-O2/-O3</code>.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License"></a>
  <a href="https://github.com/kklemon/gpucc"><img src="https://img.shields.io/badge/upstream-kklemon%2Fgpucc-grey.svg" alt="Upstream kklemon/gpucc"></a>
</p>

<p align="center">
  <a href="docs/architecture.md">Architecture</a> &middot;
  <a href="docs/benchmarks.md">Benchmarks</a> &middot;
  <a href="docs/linux-kernel.md">Linux Kernel Boot</a> &middot;
  <a href="docs/daemon.md">Daemon Mode</a>
</p>

---

**`gpucc-arm64`** is a fork of [kklemon/gpucc](https://github.com/kklemon/gpucc), an end-to-end C compiler written in CUDA where **preprocessing, lexing, structural indexing, type/declaration analysis, parsing, IR optimization, register allocation, machine code generation (`x86-64` and `AArch64`), and ELF64 `.o` emission** all execute directly on the GPU.

The host CPU does zero C parsing or codegen: it copies deduplicated source bytes to VRAM once, launches the CUDA compiler kernels, and writes the resulting ELF64 objects to disk.

## Fork Additions (`gpucc-arm64`)

- **AArch64 Backend (`src/gpu_arm64_enc.cuh`, `src/arch_arm64.cu`, `src/gpu_elf.cuh`)**:
  - Enabled via `--arm64`, `--target=aarch64-*` / `--target=arm64-*`, `-target aarch64-*`, or `-march=armv8*` / `-march=armv9*`.
  - Emits `EM_AARCH64` (`183`) ELF64 objects with AArch64 relocation mapping across all `elf_write_rela_64` sites.
  - Verified against `aarch64-linux-gnu-objdump -d` (0 invalid encodings) and linked into Linux AArch64 PIE and Android 35 (`/system/bin/linker64`) PIE binaries with Android NDK r27.
  - Split into its own CUDA translation unit (`arch_arm64.cu`) for fast incremental `sm_89` rebuilds.
- **Staged GPU Optimizer (`src/arch_opt.cu`, `-O0` / `-O1` / `-O2` / `-O3`)**:
  - `-O1` (`-O`): promotes expression-stack `PUSH`/`POP` pairs to scratch registers (`R8, R9, R10, RDI, RSI, RDX`), folds power-of-two `imul` to `shl`, eliminates redundant `mov`/`movsxd`/`jmp`, folds binary ALU copies, fuses loop-header compares, and folds dead post-increments.
  - `-O2` (`-Os`, `-Oz`): allocates up to 3 additional hot locals into `R8..R10` in leaf functions, runs a 24-step dead-register liveness check, and fuses direct accumulators.
  - `-O3` (`-Ofast`): target-agnostic 4× unrolling for canonical counted loops with `i + 3 < n` guard and scalar tail loop.
- **Ninja & `ccache` Integration (`src/main.cu`, `src/gpucc_client.c`, `src/host_vfs.hpp`)**:
  - Quoted and nested `@file.rsp` response file parsing.
  - Depfile emission (`-MD`, `-MMD`, `-MF`, `-MT`, `-MQ`, `-MP`), `--version`, and `-dumpversion`.
  - Dynamic daemon request batching; verified with Ninja 1.13.2 + `ccache` 4.14.4 (`CCACHE_DEPEND=1`, 33/33 direct hits).

### Staged Optimizer Benchmark

Measured on **AMD Ryzen 7 7735HS** (`x86_64`, compiled on **RTX 4050 Laptop `sm_89`**, `nvcc 13.5`). All suites pass (`c99_torture.c` 39/39, `kernel_features_test.c`, `asm_torture.c`).

| Compiler | `fib` (ms) | `dot` (ms) | `crc` (ms) | `matmul` (ms) | Total (ms) |
|---|---:|---:|---:|---:|---:|
| `gpucc -O0` | 33.86 | 14.12 | 4.07 | 10.15 | 62.20 |
| `gpucc -O1` | 34.65 | 7.90 | 4.15 | 7.78 | 54.47 |
| `gpucc -O2` | 34.06 | 7.90 | 4.16 | 7.76 | 53.89 |
| `gpucc -O3` | 34.06 | 7.66 | 4.16 | 7.70 | 53.57 |
| `gcc -O0` | 25.23 | 12.24 | 10.41 | 6.17 | 54.04 |
| `gcc -O1` | 19.59 | 4.01 | 3.79 | 1.16 | 28.54 |
| `gcc -O2` | 15.19 | 3.83 | 3.82 | 1.64 | 24.48 |
| `gcc -O3` | 11.56 | 3.62 | 3.79 | 0.77 | 19.75 |

AArch64 `-O3` GPU compile profile: `GPU_Total 14.73 ms` (`OptRA 1.31 ms`, `Lower 1.00 ms`, `ELF 0.21 ms`, `Wall_Total 47.76 ms`). CSE, LICM, NEON auto-vectorization, and on-device Android 35 ARM64 runtime execution are not yet completed.

### Upstream Reference Benchmarks (`x86_64`)

Measured on an **NVIDIA RTX 3090** (warm daemon via `gpucc-client`) vs. **31-vCPU AMD EPYC 7H12** (`-j32`):

| Codebase | Files | LOC | `gpucc` (RTX 3090) | `gcc -j32` (EPYC) | Speedup | Verification |
|---|---:|---:|---:|---:|---:|---|
| **SQLite 3.47** (amalgamation) | 2 | 294K | **~0.06 s** | ~3.8 s (`-O0`) | **~61×** | Bit-identical SQL output |
| **FFmpeg 7.1** (pure C99) | 1,891 | 905K | **~0.21 s** | ~7.5 s (`-O0`) | **~35×** | Bit-exact `libavutil` / `swscale` |
| **Linux 6.12.6 UP** (`x86_64`) | 695 | 614K | **~0.24 s** | ~11.6 s (`-O2`) | **~47×** | Boots live in QEMU |
| **Linux 6.12.6 SMP** (`x86_64`) | 1,648 | 1.46M | **~0.56 s** | ~27.6 s (`-O2`) | **~49×** | Boots live in QEMU (`-smp 2`) |

Also verified bit-identical against `gcc -O2` on **zlib**, **Lua 5.4**, **zstd**, and **mbedTLS**. See [docs/benchmarks.md](docs/benchmarks.md) for cold-start numbers, per-stage timings, and generated binary performance.

> [!WARNING]
> **`gpucc` is an experimental, very early-stage implementation.** It was built as a proof of concept to explore compiling real-world C codebases on a GPU. Expect rough edges, incomplete language coverage, and breaking changes. Do not use it for production builds (unless you're in a hurry and need to compile a bootable Linux kernel within a second for whatever reason; who am I to judge).

---

## Quickstart

**Requirements**: Linux (`x86_64`), NVIDIA GPU, CUDA Toolkit (`nvcc`), and a host C compiler (`cc`/`gcc`) for linking (plus `aarch64-linux-gnu-gcc` or Android NDK for AArch64 linking).

```bash
# Build gpucc (auto-detects your GPU architecture via nvidia-smi)
make -j$(nproc)

# Run the C99, kernel-features, and inline-asm torture suites
make test

# Compile and link a C program directly (x86-64)
./build/gpucc -O3 hello.c -o hello && ./hello

# Compile to an AArch64 ELF64 object and link for Android 35 (NDK r27)
./build/gpucc --target=aarch64-linux-android35 -O3 -c hello.c -o hello.o
aarch64-linux-android35-clang -fPIE -pie hello.o -o hello_android

# Compile a multi-file project into .o files with per-stage GPU profiling
./build/gpucc --profile --outdir /tmp/objs -Iinclude src/*.c

# Use with ccache + Ninja (depfile emission + response files)
CCACHE_DEPEND=1 ccache ./build/gpucc-client -MMD -MF obj.d -MT obj.o @flags.rsp -c src.c -o obj.o
```

For sub-second repeat builds (avoiding ~150 ms CUDA startup), see [Daemon Mode](docs/daemon.md).

---

## How It Works

```mermaid
flowchart LR
    VFS["Host VFS<br/>(1x H2D copy)"] --> PP["GPU Preprocessor<br/>+ Multi-PCH"]
    PP --> LEX["9-State DFA<br/>Monoid Lexer"]
    LEX --> IDX["Radix-Sort<br/>Brace Indexer"]
    IDX --> DECL["GPU Decl Pass<br/>+ Dead-Code BFS"]
    DECL --> CG["GPU Parse → IR<br/>→ Opt (-O1..-O3) → RegAlloc<br/>→ x86-64 / AArch64"]
    CG --> ELF["Parallel GPU<br/>ELF64 Emitter"]
```

- **9-State DFA Monoid Lexing**: C lexical states are packed into a 64-bit finite transformation monoid and resolved across raw source bytes via parallel prefix scan, followed by shared-memory coalesced tokenization.
- **Parallel Structural Indexing**: Brace nesting depth is computed via prefix sum and matched with a radix sort, giving every thread $O(1)$ `{` ↔ `}` jumps to skip function bodies during declaration analysis.
- **Automatic Multi-PCH in VRAM**: Common header closures (like Linux kernel headers) are preprocessed and declaration-parsed once and cloned across translation units on GPU.
- **Function- & Intra-Function Parallelism**: Live functions are work-stolen across SMs, and giant functions (such as SQLite's `sqlite3VdbeExec`) split `switch` arms across parallel GPU workers.

For the full pipeline breakdown and the four explored GPU architectures (`--arch=A|B|C|D`), see [docs/architecture.md](docs/architecture.md).

---

## Booting Linux 6.12.6 in QEMU

All **1,648 C files** of an expanded `x86_64` SMP Linux 6.12.6 kernel (SMP, PCI, ACPI, VirtIO, TCP/IP, ext4, overlayfs, cgroups, io_uring, 40 crypto drivers) compile on GPU and boot cleanly in QEMU (`-smp 2`):

```text
Linux (none) 6.12.6 #2 SMP x86_64 GNU/Linux
nproc: 2 | online: 0-1
PCI devices: 8 | VirtIO devices: 2
PING 127.0.0.1: 2 packets transmitted, 2 received, 0% packet loss
crypto drivers: 40
cgroups: cpu cpuacct blkio devices freezer pids
GPUCC_VM_BOOT_OK
```

Full kernel ABI details, inline-assembly handling, and object accounting are in [docs/linux-kernel.md](docs/linux-kernel.md).

---

## Current Limitations

- **Experimental research compiler**: Built to test how far full-GPU compilation can go, not a drop-in production replacement for GCC or Clang.
- **`-O0` / `-O1` codegen tier**: Optimizes for compile speed (peepholes + loop-weighted register allocation), not `-O2`/`-O3` runtime throughput. Generated code is competitive with `gcc -O0` (and up to 50% smaller on `zstd`), but trails `gcc -O2` by ~2–7× on compute-heavy loops.
- **Minimal diagnostics**: Targets valid C99 / GNU-C codebases and does not yet produce rich human-readable syntax error messages.
- **Inline assembly**: ~92% of kernel functions emit x86-64 machine code and ELF64 directly on the GPU; the ~8% with complex directive/label GNU inline `asm` are lowered to compact slices, assembled in-process on the host CPU (`host_mini_x86_asm.hpp`), and merged in memory with zero `/usr/bin/as` forks.
- **CUDA-only**: Requires an NVIDIA GPU (`sm_75`+ tested; auto-detected by `Makefile`).

---

## Roadmap

- [ ] **Full C99 compliance**. Close remaining edge cases in preprocessor, types, and ABI lowering
- [ ] **Broader C standards**. Fuller C11, C17, and C23 support
- [ ] **Optimization levels**. `-O1` / `-O2` GPU IR passes, broader inlining, and improved register allocation
- [ ] **GPU-native linking**. Move symbol resolution and ELF linking onto the GPU alongside compilation
- [ ] **Debug symbols**. DWARF (`-g`) emission for `gdb` / profiling
- [ ] **Better diagnostics**. Source-mapped error messages, warnings, and recovery
- [ ] **Wider GPU support & tuning**. Optimize across more NVIDIA architectures, and explore AMD GPU support (HIP / ROCm)
- [ ] **Expanded test suite**. Broader C conformance tests, fuzzing, and automated regression checks
- [ ] **C++ support**. Exploratory frontend/IR work for a practical C++ subset

---

## Documentation

- [docs/architecture.md](docs/architecture.md) — GPU frontend/backend pipeline, Multi-PCH, and repository layout
- [docs/benchmarks.md](docs/benchmarks.md) — Detailed compile-time, per-stage, and generated-binary benchmarks
- [docs/linux-kernel.md](docs/linux-kernel.md) — Compiling and booting Linux 6.12.6 in QEMU
- [docs/daemon.md](docs/daemon.md) — Resident GPU daemon & zero-CUDA `gpucc-client`

## Credits

- Upstream GPU C compiler: [kklemon/gpucc](https://github.com/kklemon/gpucc)
- `gpucc-arm64` fork (AArch64 backend, Ninja/`ccache` integration, and `-O1`/`-O2`/`-O3` GPU optimizer): [IRedDragonICY](https://github.com/IRedDragonICY) with `gemini-4-neon-2-xhigh`

## License

[MIT](LICENSE)
