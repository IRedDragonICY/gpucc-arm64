cmake_minimum_required(VERSION 3.20)

# Auto-detect GPU compute capability if CMAKE_CUDA_ARCHITECTURES is not explicitly specified
if(NOT DEFINED CMAKE_CUDA_ARCHITECTURES)
    execute_process(
        COMMAND nvidia-smi --query-gpu=compute_cap --format=csv,noheader
        OUTPUT_VARIABLE _GPU_CC
        ERROR_QUIET
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    string(REGEX REPLACE "\n.*" "" _GPU_CC "${_GPU_CC}")
    string(REPLACE "." "" _GPU_CC "${_GPU_CC}")
    if(_GPU_CC MATCHES "^[0-9]+$")
        set(CMAKE_CUDA_ARCHITECTURES "${_GPU_CC}" CACHE STRING "CUDA SM architecture" FORCE)
    else()
        set(CMAKE_CUDA_ARCHITECTURES "75" CACHE STRING "CUDA SM architecture" FORCE)
    endif()
endif()

project(gpucc LANGUAGES C CXX CUDA)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CUDA_STANDARD 17)
set(CMAKE_CUDA_STANDARD_REQUIRED ON)

# Enforce -rdc=false (no relocatable device code) globally for maximum SASS/register efficiency
set(CMAKE_CUDA_SEPARABLE_COMPILATION OFF)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")

find_package(Threads REQUIRED)
find_package(CUDAToolkit REQUIRED)

# Zero-CUDA pure-C thin client
add_executable(gpucc-client src/daemon/gpucc_client.c)
target_include_directories(gpucc-client PRIVATE "${CMAKE_SOURCE_DIR}/src")
target_compile_options(gpucc-client PRIVATE -O2 -Wall -Wextra)

# Pure-host C++ modules (compiled natively by g++ -O3 -mavx2, zero nvcc overhead!)
add_library(gpucc_host OBJECT
    src/host/elf/ar_writer.cpp
    src/host/elf/elf_merge.cpp
    src/host/asm/mini_elf_builder.cpp
    src/host/asm/att_expr.cpp
    src/host/asm/att_parser.cpp
    src/host/asm/att_encoder.cpp
    src/host/asm/gas_serialize.cpp
    src/host/asm/inproc_asm.cpp
    src/host/vfs/vfs_cache.cpp
    src/host/vfs/vfs_scanner.cpp
    src/host/vfs/pch_planner.cpp
    src/host/vfs/vfs_upload.cpp
    src/frontend/preprocess/pp_driver.cpp
    src/frontend/frontend.cpp
    src/backend/arch_d/hybrid_finalize.cpp
    src/backend/arch_d/multi_pch.cpp
    src/backend/arch_d/arch_d_driver.cpp
    src/daemon/daemon_state.cpp
    src/daemon/daemon_ipc.cpp
    src/driver/cli.cpp
    src/driver/output_writer.cpp
    src/driver/linker.cpp
    src/driver/wave_runner.cpp
)
target_include_directories(gpucc_host PUBLIC "${CMAKE_SOURCE_DIR}/src")
target_link_libraries(gpucc_host PUBLIC CUDA::cudart Threads::Threads)
target_compile_options(gpucc_host PRIVATE -O3 -mavx2 -Wall -Wextra -Wno-unused-parameter)

# Frontend GPU stages (-O3 --ptxas-options=-O3)
set(GPUCC_FRONTEND_CUDA_SOURCES
    src/frontend/preprocess/pp_pass0.cu
    src/frontend/preprocess/pp_presplit.cu
    src/frontend/preprocess/pp_pass1_fast.cu
    src/frontend/preprocess/pp_pass1_fallback.cu
    src/frontend/preprocess/pp_pass2.cu
    src/frontend/lexer.cu
    src/frontend/struct_index.cu
)
set_source_files_properties(${GPUCC_FRONTEND_CUDA_SOURCES} PROPERTIES
    COMPILE_OPTIONS "-O3;--ptxas-options=-O3"
)

# Backend & shared GPU stages (-O3 -Xcompiler -O3,-mavx2 --ptxas-options=-O2)
set(GPUCC_BACKEND_CUDA_SOURCES
    src/core/gpu_primitives.cu
    src/backend/decl/decl_pass.cu
    src/backend/decl/reach_classify.cu
    src/backend/decl/icf.cu
    src/backend/codegen/parse_lean.cu
    src/backend/codegen/parse_ir.cu
    src/backend/codegen/mini_gas_pack.cu
    src/backend/ir/ir_opt_regalloc.cu
    src/backend/ir/ir_lower_x86.cu
    src/backend/elf/elf_emit.cu
)
set_source_files_properties(${GPUCC_BACKEND_CUDA_SOURCES} PROPERTIES
    COMPILE_OPTIONS "-O3;-Xcompiler;-O3,-mavx2;--ptxas-options=-O2"
)

# Main GPU C compiler
add_executable(gpucc
    $<TARGET_OBJECTS:gpucc_host>
    src/driver/main.cpp
    ${GPUCC_FRONTEND_CUDA_SOURCES}
    ${GPUCC_BACKEND_CUDA_SOURCES}
)
target_include_directories(gpucc PRIVATE "${CMAKE_SOURCE_DIR}/src")
target_link_libraries(gpucc PRIVATE CUDA::cudart Threads::Threads)
set_target_properties(gpucc PROPERTIES CUDA_SEPARABLE_COMPILATION OFF)

set_source_files_properties(src/driver/main.cpp PROPERTIES
    COMPILE_OPTIONS "-O3;-mavx2;-Wall;-Wextra;-Wno-unused-parameter"
)

# Pure-host C++ unit test suite (compiles & runs without launching any CUDA kernels)
add_executable(test_host_modules
    tests/test_host_modules.cpp
    src/host/elf/ar_writer.cpp
    src/host/elf/elf_merge.cpp
    src/host/asm/mini_elf_builder.cpp
    src/host/asm/att_expr.cpp
    src/host/asm/att_parser.cpp
    src/host/asm/att_encoder.cpp
    src/driver/cli.cpp
)
target_include_directories(test_host_modules PRIVATE "${CMAKE_SOURCE_DIR}/src")
target_compile_options(test_host_modules PRIVATE -O2 -Wall -Wextra -Wno-unused-parameter)

# CTest integration
enable_testing()
add_test(NAME host_modules COMMAND $<TARGET_FILE:test_host_modules>)
add_test(NAME c99_torture
    COMMAND sh -c "$<TARGET_FILE:gpucc> ${CMAKE_SOURCE_DIR}/tests/c99_torture.c -lm -o ${CMAKE_BINARY_DIR}/test_c99_torture && ${CMAKE_BINARY_DIR}/test_c99_torture"
)
add_test(NAME kernel_features
    COMMAND sh -c "$<TARGET_FILE:gpucc> -D__GNUC__=13 -funsigned-char ${CMAKE_SOURCE_DIR}/tests/kernel_features_test.c -o ${CMAKE_BINARY_DIR}/test_kernel_features && ${CMAKE_BINARY_DIR}/test_kernel_features"
)
add_test(NAME asm_torture
    COMMAND sh -c "$<TARGET_FILE:gpucc> ${CMAKE_SOURCE_DIR}/tests/asm_torture.c -o ${CMAKE_BINARY_DIR}/test_asm_torture && ${CMAKE_BINARY_DIR}/test_asm_torture"
)
