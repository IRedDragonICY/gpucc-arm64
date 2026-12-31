#pragma once
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace gpucc::klink {

struct KallsymsSymInput {
    uint64_t addr;         // Final symbol VMA (populated after layout)
    uint32_t name_off;     // Offset into flat name_blob (NUL-terminated ASCII)
    uint16_t name_len;     // Length of name (without NUL, < 512)
    uint8_t  sym_type;     // nm-style type char ('T', 't', 'W', 'D', 'A', ...)
    uint8_t  flags;        // bit0: is_percpu, bit1: is_weak, bit2: is_provide
};

struct KallsymsLayout {
    uint32_t reserved_num_syms = 0;
    uint32_t reserved_names_bytes = 0;

    uint32_t off_num_syms = 0;
    uint32_t off_names = 0;
    uint32_t off_markers = 0;
    uint32_t off_token_table = 0;
    uint32_t off_token_index = 0;
    uint32_t off_offsets = 0;
    uint32_t off_relative_base = 0;
    uint32_t off_seqs_of_names = 0;
    uint32_t total_size = 0;
};

KallsymsLayout compute_kallsyms_layout(uint32_t num_syms, uint32_t total_encoded_name_bytes);
bool kallsyms_is_ignored_name(const char* name, size_t len);
bool kallsyms_may_be_provide_symbol(const char* name, size_t len);

// Zero-copy raw pointer overload (can pass pinned host buffers directly!)
bool gpu_generate_kallsyms_raw(
    uint8_t* d_out_img,
    uint64_t kallsyms_file_off,
    const KallsymsLayout& layout,
    const KallsymsSymInput* syms_ptr,
    uint32_t num_syms,
    const char* name_blob_ptr,
    size_t name_blob_size,
    bool syms_already_pinned,
    bool absolute_percpu,
    std::string& err);

inline bool gpu_generate_kallsyms(
    uint8_t* d_out_img,
    uint64_t kallsyms_file_off,
    const KallsymsLayout& layout,
    const std::vector<KallsymsSymInput>& syms,
    const std::vector<char>& name_blob,
    bool absolute_percpu,
    std::string& err)
{
    return gpu_generate_kallsyms_raw(
        d_out_img, kallsyms_file_off, layout,
        syms.data(), (uint32_t)syms.size(),
        name_blob.data(), name_blob.size(),
        false, absolute_percpu, err);
}

} // namespace gpucc::klink
