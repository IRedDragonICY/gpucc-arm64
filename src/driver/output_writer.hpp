#pragma once
#include "core/compiler_api.hpp"
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include <thread>
#include <vector>

struct WriteJob {
    const uint8_t* base_ptr = nullptr;
    std::vector<uint8_t> fallback_buf;
    std::vector<uint32_t> tu_off;
    std::vector<uint32_t> tu_size;
    OutputSink sink;
    bool append_archive = false;
    bool precreated = false;
};

// Background --outdir 0-byte Pre-Creator:
// Pre-creates empty .o files on 4 CPU threads concurrently with GPU compile so final
// O_WRONLY writes scale cleanly across 16 threads with zero inode lock contention.
struct OutdirPrecreator {
    std::vector<std::thread> ths;
    std::unique_ptr<std::atomic<uint32_t>[]> wave_done;
    std::vector<uint32_t> wave_counts;
    bool active = false;

    void start(int dir_fd, const std::vector<std::string>& rel_names, uint32_t batch_size, uint32_t nwaves);
    bool wait_wave(uint32_t w);
    void join_all();
    ~OutdirPrecreator();
};

// Manages double-buffered D2H host staging buffers:
// - Daemon mode: borrows persistent cudaMallocHost buffers (0ms alloc, 24.9 GB/s D2H)
// - Cold start: background mmap + MADV_HUGEPAGE + parallel pre-fault + optional cudaHostRegister
struct PinnedBufferMgr {
    uint8_t* h_pinned[2] = {nullptr, nullptr};
    size_t   h_pinned_cap = 0;
    bool     is_daemon = false;
    bool     is_mmap = false;
    bool     is_registered = false;
    bool     pin_started = false;
    bool     reg_started = false;
    uint32_t total_tus = 0;
    uint32_t batch_size = 0;
    uint32_t num_waves = 0;
    std::thread bg_pin_thr;
    std::thread bg_reg_thr;

    void init_daemon(uint8_t* p0, uint8_t* p1, size_t cap);
    void init_cold(uint32_t tot_tus, uint32_t bsz, uint32_t nwaves);
    void launch_bg_pin();
    void launch_bg_reg();
    void join();
    void release_cold();
};

void write_all_parallel(const WriteJob& j, bool& err);
