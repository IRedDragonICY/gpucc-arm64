#pragma once
#include <cstdint>
#include <string>

namespace gpucc::klink {

// ============================================================
// GPU Sorttable (Linux x86-64 __ex_table & ORC unwind tables)
// Sorts directly inside d_out_img in VRAM in < 0.2 ms.
// ============================================================

struct SorttableParams {
    bool has_extable = false;
    uint64_t extable_file_off = 0;
    uint64_t extable_size = 0;

    bool has_sort_needed_flag = false;
    uint64_t sort_needed_file_off = 0;

    bool has_orc = false;
    uint64_t orc_ip_file_off = 0;
    uint64_t orc_ip_vaddr = 0;
    uint64_t orc_ip_size = 0;
    uint64_t orc_unwind_file_off = 0;
    uint64_t orc_unwind_size = 0;
};

bool gpu_run_sorttable(uint8_t* d_out_img, const SorttableParams& p, std::string& err);

} // namespace gpucc::klink
