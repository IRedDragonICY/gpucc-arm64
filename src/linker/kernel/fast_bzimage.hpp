#pragma once
#include <cstddef>
#include <cstdint>
#include <string>

namespace gpucc::klink {

// ============================================================
// Fast (< 15 ms) In-Memory Linux x86-64 bzImage Packager
// Replaces: objcopy + gzip -9 + mkpiggy + gcc + ld(compressed)
//           + objcopy + gcc(header.S) + ld(setup) + tools/build
// ============================================================

struct BzImageVmlinuxInfo {
    uint64_t vo_text = 0;
    uint64_t vo_start_rodata = 0;
    uint64_t vo_bss_start = 0;
    uint64_t vo_end = 0;
};

struct BzImageTimings {
    double gzip_ms = 0.0;
    double link_compressed_ms = 0.0;
    double patch_crc_write_ms = 0.0;
    double total_ms = 0.0;
};

// Build a bootable Linux bzImage directly from an in-memory stripped vmlinux ELF buffer.
bool build_linux_bzimage(
    const uint8_t* vmlinux_elf,
    size_t vmlinux_sz,
    const BzImageVmlinuxInfo& vo,
    const std::string& linux_tree_dir,
    const std::string& out_bzimage_path,
    BzImageTimings* timings_out,
    std::string& err,
    int num_threads = 0);

// Fast parallel IEEE 802.3 CRC32 (standard init=0xffffffff, final=^0xffffffff)
uint32_t fast_crc32_parallel(const uint8_t* data, size_t len, int num_threads = 0);
uint32_t crc32_combine_gf2(uint32_t crc1, uint32_t crc2, size_t len2);

} // namespace gpucc::klink
