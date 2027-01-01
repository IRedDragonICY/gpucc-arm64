CC := gcc
NVCC := nvcc
GPU_ARCH ?= $(shell nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | head -n1 | tr -d '.' | sed 's/^/sm_/' | grep -E '^sm_[0-9]+$$' || echo sm_75)
NVCC_FLAGS := -O2 --ptxas-options=-O1 -arch=$(GPU_ARCH) -std=c++17

OBJS := build/frontend.o build/arch_abc.o build/arch_d.o build/arch_arm64.o build/arch_opt.o build/main.o

all: build/gpucc build/gpucc-client

build:
	mkdir -p build

build/gpucc-client: src/gpucc_client.c | build
	$(CC) -O2 -Wall -Wextra $< -o $@

build/frontend.o: src/frontend.cu src/common.cuh src/compiler_api.hpp src/gpu_preprocess.cuh src/gpu_lexer.cuh src/gpu_struct_index.cuh | build
	$(NVCC) -O3 --ptxas-options=-O3 -arch=$(GPU_ARCH) -std=c++17 -c $< -o $@

build/arch_abc.o: src/arch_abc.cu src/common.cuh src/compiler_api.hpp src/gpu_x86_enc.cuh src/gpu_types.cuh src/gpu_decl_pass.cuh src/gpu_func_codegen.cuh src/gpu_elf.cuh | build
	$(NVCC) $(NVCC_FLAGS) -c $< -o $@

build/arch_d.o: src/arch_d.cu src/common.cuh src/compiler_api.hpp src/gpu_x86_enc.cuh src/gpu_types.cuh src/gpu_decl_pass.cuh src/gpu_func_codegen.cuh src/gpu_ir.cuh src/gpu_parse_lean.cuh src/gpu_elf.cuh src/host_asm_emit.hpp src/host_mini_x86_asm.hpp src/host_elf_merge.hpp | build
	$(NVCC) -O3 -Xcompiler -O3,-mavx2 --ptxas-options=-O2 -arch=$(GPU_ARCH) -std=c++17 -c $< -o $@

build/arch_arm64.o: src/arch_arm64.cu src/common.cuh src/compiler_api.hpp src/gpu_x86_enc.cuh src/gpu_arm64_enc.cuh src/gpu_ir.cuh | build
	$(NVCC) -O3 -Xcompiler -O3,-mavx2 --ptxas-options=-O2 -arch=$(GPU_ARCH) -std=c++17 -c $< -o $@

build/arch_opt.o: src/arch_opt.cu src/common.cuh src/compiler_api.hpp src/gpu_x86_enc.cuh src/gpu_ir.cuh | build
	$(NVCC) -O3 -Xcompiler -O3,-mavx2 --ptxas-options=-O2 -arch=$(GPU_ARCH) -std=c++17 -c $< -o $@

build/main.o: src/main.cu src/common.cuh src/compiler_api.hpp src/host_vfs.hpp | build
	$(NVCC) -O3 -Xcompiler -O3,-mavx2 --ptxas-options=-O1 -arch=$(GPU_ARCH) -std=c++17 -c $< -o $@

build/gpucc: $(OBJS)
	$(NVCC) $(NVCC_FLAGS) $(OBJS) -o $@

test: all
	@echo "==> Running C99 torture suite (Arch D -O0)..."
	./build/gpucc tests/c99_torture.c -lm -o build/test_c99_torture && ./build/test_c99_torture
	@echo "==> Running C99 torture suite (Arch D -O3)..."
	./build/gpucc -O3 tests/c99_torture.c -lm -o build/test_c99_torture_o3 && ./build/test_c99_torture_o3
	@echo "==> Running kernel features test suite..."
	./build/gpucc -D__GNUC__=13 -funsigned-char tests/kernel_features_test.c -o build/test_kernel_features && ./build/test_kernel_features
	@echo "==> Running inline asm torture suite..."
	./build/gpucc tests/asm_torture.c -o build/test_asm_torture && ./build/test_asm_torture
	@echo "==> Running -O3 optimizer differential torture suite..."
	./build/gpucc -O3 tests/opt_torture.c -o build/test_opt_torture && ./build/test_opt_torture
	@echo "==> Running -O3 scheduler & auto-vectorizer torture suite..."
	./build/gpucc -O3 tests/sched_vec_torture.c -o build/test_sched_vec_torture && ./build/test_sched_vec_torture
	@if command -v qemu-aarch64-static >/dev/null 2>&1 && command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then \
		set -e; \
		echo "==> Running LIVE AArch64 -O3 opt_torture suite (qemu-aarch64-static)..."; \
		./build/gpucc --target=aarch64-linux-gnu -O3 -c tests/opt_torture.c -o build/test_opt_torture_arm64.o; \
		aarch64-linux-gnu-gcc build/test_opt_torture_arm64.o -o build/test_opt_torture_arm64; \
		qemu-aarch64-static -L /usr/aarch64-linux-gnu build/test_opt_torture_arm64; \
		echo "==> Running LIVE AArch64 -O3 sched_vec_torture suite (qemu-aarch64-static)..."; \
		./build/gpucc --target=aarch64-linux-gnu -O3 --sysroot=/usr/aarch64-linux-gnu -c tests/sched_vec_torture.c -o build/test_sched_vec_torture_arm64.o; \
		aarch64-linux-gnu-gcc build/test_sched_vec_torture_arm64.o -o build/test_sched_vec_torture_arm64; \
		qemu-aarch64-static -L /usr/aarch64-linux-gnu build/test_sched_vec_torture_arm64; \
		echo "==> Running LIVE AArch64 -O3 c99_torture suite (qemu-aarch64-static)..."; \
		./build/gpucc --target=aarch64-linux-gnu -O3 --sysroot=/usr/aarch64-linux-gnu -c tests/c99_torture.c -o build/test_c99_torture_arm64.o; \
		aarch64-linux-gnu-gcc build/test_c99_torture_arm64.o -lm -o build/test_c99_torture_arm64; \
		qemu-aarch64-static -L /usr/aarch64-linux-gnu build/test_c99_torture_arm64; \
		echo "==> Running LIVE AArch64 -O3 kernel_features_test suite (qemu-aarch64-static)..."; \
		./build/gpucc --target=aarch64-linux-gnu -O3 --sysroot=/usr/aarch64-linux-gnu -D__GNUC__=13 -funsigned-char -c tests/kernel_features_test.c -o build/test_kernel_features_arm64.o; \
		aarch64-linux-gnu-gcc build/test_kernel_features_arm64.o -o build/test_kernel_features_arm64; \
		qemu-aarch64-static -L /usr/aarch64-linux-gnu build/test_kernel_features_arm64; \
	fi
	@echo "==> All test suites passed!"

clean:
	rm -f build/*.o build/gpucc build/gpucc-client build/test_*

.PHONY: all test clean
