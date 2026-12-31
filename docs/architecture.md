# Architecture

`gpucc` is structured as a modular **CMake** project (`-rdc=false` across all CUDA translation units for maximum SASS/register efficiency) with pure-host C++ orchestration compiled natively by `g++` (`gpucc_host`) and independent `-rdc=false` CUDA stage translation units behind thin host launch APIs.

---

## 1. Host VFS & Multi-PCH Planner (`src/host/vfs/`)

Before launching kernels, the host discovers all reachable headers via multi-threaded POSIX `open/fstat/read` and SIMD `memchr('#')` BFS (`vfs_scanner.cpp`), detects `#ifndef` include guards, deduplicates files, plans automatic Multi-PCH closures (`pch_planner.cpp`), and uploads the entire source closure into a single GPU-resident Virtual File System (VFS) slab in one bulk `cudaMemcpy` (`vfs_upload.cpp`), with cross-build caching in daemon mode (`vfs_cache.cpp`).

For large multi-file builds (`--batch-size N`), the VFS stays resident in VRAM across waves.

---

## 2. Shared GPU Frontend (`src/frontend/`)

Orchestrated by pure-host `src/frontend/frontend.cpp` and `src/frontend/preprocess/pp_driver.cpp`:

### GPU Preprocessor (`src/frontend/preprocess/`)
- **Pass 0 (`pp_pass0.cu`)**: Indexes `#` directives across all VFS files using the 9-state lexical DFA, builds a shared immutable macro pool (`VfsMacroDef`), compiles `#if` bytecode, snapshots CLI `-D` / `-include` state, and folds template-constant `#if`/`#ifdef` guards (such as Linux `IS_ENABLED(CONFIG_*)`).
- **Pre-split (`pp_presplit.cu`)**: Pre-splits large/giant source gaps across parallel GPU blocks.
- **Pass 1 Fast & Fallback (`pp_pass1_fast.cu`, `pp_pass1_fallback.cu`)**: `pp_pass1_fast.cu` is strictly isolated from the full macro expander (~30 KB SASS) for maximum I-cache locality; complex `#if` expressions fall back to `pp_pass1_fallback.cu`.
- **Pass 2 (`pp_pass2.cu`)**: 2-phase chunk expander backed by a lock-free 2-way header expansion cache in VRAM, using shared iterative/recursive expanders (`pp_expand_*.cuh`).

### 9-State DFA Monoid Lexer (`src/frontend/lexer.cu`)
- Encodes C99 lexical states (normal, `//` comment, `/*` comment, string/char literals, escapes) as a 9-element finite transformation function packed into a `uint64_t` monoid element.
- A parallel prefix scan resolves every chunk's entry lexical state without sequential scanning.
- Shared-memory-staged tokenization emits coalesced Structure-of-Arrays (`TokenStreamSoA`) tokens and classifies keywords via a `constexpr` FNV-1a hash switch.

### Structural Brace Indexer (`src/frontend/struct_index.cu`)
- Computes brace nesting depth with a vectorized 2-pass `uint4` scan and stably sorts `(tu_id, depth)` pairs via `gpu_primitives.cu` (`cub::DeviceRadixSort`) to build an $O(1)$ `{` ↔ `}` match table (`d_match[]`).
- Allows the declaration pass to skip function bodies in $O(1)$ time and dispatch function bodies independently across GPU workers.

---

## 3. GPU Backend Pipeline (`src/backend/`)

`gpucc` executes a 5-stage decoupled GPU IR pipeline (Architecture D), orchestrated by pure-host `src/backend/arch_d/` (`arch_d_driver.cpp`, `multi_pch.cpp`, `hybrid_finalize.cpp`):

1. **D0 — Declaration Pass, Dead-Function BFS & ICF (`src/backend/decl/`)**:
   - `decl_pass.cu`: Multi-PCH cloning, giant-TU multi-warp prescan, top-level declarations, deferred struct/bitfield layouts, and warp-cooperative global initializers.
   - `reach_classify.cu`: GPU-parallel BFS to prune unreachable `static inline` functions, lazy deferred function signature parsing, and 3-stage const/inline helper classification.
   - `icf.cu`: Cross-TU GPU Identical-Code-Folding deduplication for identical PCH and `static inline` functions.
2. **D1 — Parse to IR (`src/backend/codegen/`)**:
   - `parse_ir.cu` + `func_compiler.cuh` (`fc_*.cuh`): Zero-divergence work-stealing parser emitting a compact 16-byte `IrOp` arena (`128-bit` stores). Giant functions split `switch` arms / `if`-chains / sequences across parallel GPU workers and stitch IR in parallel.
   - `parse_lean.cu`: Self-contained (<200 KB SASS) opt-in lean bulk parser variant.
   - `mini_gas_pack.cu`: Compacts inline-assembly slices on GPU for fast host in-process assembly.
3. **D2 — IR Peepholes & Register Allocation (`src/backend/ir/ir_opt_regalloc.cu`)**: Push/pop elimination, immediate-RHS folding, compare-branch fusion, and loop-weighted callee-saved register allocation (`RBX`, `R12–R15`).
4. **D3 — x86-64 Lowering (`src/backend/ir/ir_lower_x86.cu`)**: Encodes x86-64 + SSE2 (or `-mno-sse` / `-mcmodel=kernel`) machine code directly on GPU using the shared `X64EncoderBase` CRTP core (`src/core/x86_defs.hpp`).
5. **D4 — Parallel GPU ELF64 Emission (`src/backend/elf/elf_emit.cu`)**: Builds relocatable ELF64 `.o` buffers in parallel on GPU, transfers them via double-buffered pinned D2H, optionally merges in-process assembled inline-asm slices (`src/host/asm/`, `src/host/elf/elf_merge.cpp`), and writes to disk asynchronously or directly to a GNU `ar` archive (`src/host/elf/ar_writer.cpp`).

---

## 4. Source Layout

```text
src/
├── core/                         # Pure-POD types, ELF64/x86-64 defs, CUB primitives
│   ├── macros.hpp, types.hpp, c_types.hpp, ir_op.hpp
│   ├── elf_format.hpp, x86_defs.hpp, compiler_api.hpp
│   ├── dev_utils.cuh, gpu_primitives.{hpp,cu}
├── frontend/                     # GPU preprocessor, lexer, structural brace indexer
│   ├── frontend.cpp, lexer.{hpp,cu}, struct_index.{hpp,cu}
│   └── preprocess/               # pp_driver.cpp + pp_{pass0,presplit,pass1_fast,pass1_fallback,pass2}.cu
├── backend/
│   ├── shared/                   # type_pool, x86_enc_dev, ir_rec, tok_cursor, const_eval, c_type_parser, global_init
│   ├── decl/                     # decl_pass.{hpp,cu}, reach_classify.{hpp,cu}, icf.{hpp,cu}
│   ├── codegen/                  # parse_ir.{hpp,cu}, parse_lean.{hpp,cu}, mini_gas_pack.{hpp,cu}, func_compiler.cuh + fc_*.cuh
│   ├── ir/                       # ir_passes.hpp, ir_opt_regalloc.cu, ir_lower_x86.cu
│   ├── elf/                      # elf_emit.{hpp,cu}
│   └── arch_d/                   # Pure-host arch_d_pool.hpp, multi_pch.cpp, arch_d_driver.cpp, hybrid_finalize.{hpp,cpp}
├── host/
│   ├── vfs/                      # thread_pool, vfs_cache, vfs_scanner, pch_planner, vfs_upload
│   ├── asm/                      # mini_elf_builder, att_expr, att_parser, att_encoder, gas_serialize, inproc_asm
│   └── elf/                      # ar_writer, elf_merge
├── daemon/                       # protocol.h, daemon_state, daemon_ipc, gpucc_client.c
└── driver/                       # cli, output_writer, linker, wave_runner, main.cpp
```
