# Regression Tests (`tests/regressions/`)

This directory stores minimal, strictly valid ISO C99 regression tests produced by `cvise` via `scripts/fuzz_csmith.py --reduce-file` / `--auto-reduce` (or hand-minimized from `scripts/fuzz_abi.py` and `scripts/run_benchmark_tests.py` findings).

## Reduction Invariants

Every regression file committed here is verified against all four gates:
1. Strict ISO C99 syntax & type-safety check under `clang -std=c99 -Wall -Wextra -Werror -pedantic-errors -fsyntax-only`.
2. Zero Undefined Behavior under `clang -std=c99 -O1 -fsanitize=undefined,address -fno-sanitize-recover=all`.
3. Exact output equivalence between `clang -std=c99 -O1` and `gcc -std=c99 -O2` (no unspecified evaluation-order dependencies).
4. Deterministic stdout comparison when compiled by `gpucc` vs the golden reference.

## Adding a Reduced Reproducer

```bash
python3 scripts/fuzz_csmith.py \
  --compiler gpucc \
  --reduce-file /tmp/gpucc_phase2_csmith/seed_42.c \
  --reduce-out-dir tests/regressions
```
