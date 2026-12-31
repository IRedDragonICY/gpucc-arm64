#pragma once
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

// Fast Zero-Copy GNU `ar` archive writer via writev() (1 sequential pass, zero bulk buffer copy)
bool write_gnu_ar_archive(
    const std::string& path,
    const std::vector<std::string>& names,
    const std::vector<const uint8_t*>& ptrs,
    const std::vector<size_t>& sizes,
    bool append = false);
