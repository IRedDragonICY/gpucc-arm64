#include "driver/output_writer.hpp"
#include "core/dev_utils.cuh"
#include "host/elf/ar_writer.hpp"
#include "host/vfs/thread_pool.hpp"
#include <algorithm>
#include <cstdio>
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>

void OutdirPrecreator::start(int dir_fd, const std::vector<std::string>& rel_names, uint32_t batch_size, uint32_t nwaves) {
    if (dir_fd < 0 || rel_names.size() < 32 || nwaves == 0) return;
    active = true;
    wave_done.reset(new std::atomic<uint32_t>[nwaves]);
    wave_counts.resize(nwaves, 0);
    for (uint32_t w = 0; w < nwaves; w++) {
        wave_done[w].store(0, std::memory_order_relaxed);
        uint32_t ws = w * batch_size;
        uint32_t wc = (ws + batch_size <= rel_names.size()) ? batch_size : ((uint32_t)rel_names.size() - ws);
        wave_counts[w] = wc;
    }
    const unsigned nthr = 4;
    ths.reserve(nthr);
    for (unsigned t = 0; t < nthr; t++) {
        ths.emplace_back([this, dir_fd, &rel_names, batch_size, nwaves, t, nthr]() {
            for (uint32_t w = 0; w < nwaves; w++) {
                uint32_t ws = w * batch_size;
                uint32_t wc = wave_counts[w];
                uint32_t mine = 0;
                for (uint32_t i = t; i < wc; i += nthr) {
                    int fd = ::openat(dir_fd, rel_names[ws + i].c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
                    if (fd >= 0) ::close(fd);
                    mine++;
                }
                if (mine > 0) wave_done[w].fetch_add(mine, std::memory_order_release);
            }
        });
    }
}

bool OutdirPrecreator::wait_wave(uint32_t w) {
    if (!active || w >= wave_counts.size()) return false;
    uint32_t target = wave_counts[w];
    while (wave_done[w].load(std::memory_order_acquire) < target) {
        std::this_thread::yield();
    }
    return true;
}

void OutdirPrecreator::join_all() {
    for (auto& th : ths) if (th.joinable()) th.join();
    ths.clear();
    active = false;
}

OutdirPrecreator::~OutdirPrecreator() {
    join_all();
}

void PinnedBufferMgr::init_daemon(uint8_t* p0, uint8_t* p1, size_t cap) {
    is_daemon = true;
    h_pinned[0] = p0;
    h_pinned[1] = p1;
    h_pinned_cap = cap;
}

void PinnedBufferMgr::init_cold(uint32_t tot_tus, uint32_t bsz, uint32_t nwaves) {
    is_daemon = false;
    total_tus = tot_tus;
    batch_size = bsz;
    num_waves = nwaves;
    if (total_tus >= 16) {
        launch_bg_pin();
    }
}

void PinnedBufferMgr::launch_bg_pin() {
    if (is_daemon || pin_started) return;
    pin_started = true;
    bool high_vram = (gpu_dev_info().vram_bytes >= (20ULL << 30));
    size_t cap_hi = high_vram ? (160ULL * 1024 * 1024) : (64ULL * 1024 * 1024);
    size_t est = (total_tus >= 32)
                     ? std::min(cap_hi, std::max<size_t>(16ULL * 1024 * 1024, (size_t)batch_size * 240ULL * 1024ULL))
                     : (8ULL * 1024 * 1024);
    h_pinned_cap = (est + 4095u) & ~size_t(4095u);
    is_mmap = true;
    int n_slots = (num_waves > 1) ? 2 : 1;
    bg_pin_thr = std::thread([this, n_slots]() {
        for (int s = 0; s < n_slots; s++) {
            void* p = ::mmap(nullptr, h_pinned_cap, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (p != MAP_FAILED) {
                ::madvise(p, h_pinned_cap, MADV_HUGEPAGE);
                uint8_t* bp = (uint8_t*)p;
                size_t n_pages = (h_pinned_cap + 4095u) / 4096u;
                global_vfs_pool().parallel_for(n_pages, [bp](size_t pg) {
                    bp[pg * 4096u] = 0;
                }, 1024);
                h_pinned[s] = bp;
            } else {
                h_pinned[s] = nullptr;
            }
        }
    });
}

void PinnedBufferMgr::launch_bg_reg() {
    if (is_daemon || reg_started || num_waves <= 1) return;
    launch_bg_pin();
    reg_started = true;
    int n_slots = (num_waves > 1) ? 2 : 1;
    bg_reg_thr = std::thread([this, n_slots]() {
        if (bg_pin_thr.joinable()) bg_pin_thr.join();
        for (int s = 0; s < n_slots; s++) {
            if (h_pinned[s]) {
                if (cudaHostRegister(h_pinned[s], h_pinned_cap, cudaHostRegisterDefault) == cudaSuccess) {
                    is_registered = true;
                }
            }
        }
    });
}

void PinnedBufferMgr::join() {
    if (bg_reg_thr.joinable()) bg_reg_thr.join();
    if (bg_pin_thr.joinable()) bg_pin_thr.join();
}

void PinnedBufferMgr::release_cold() {
    join();
    if (is_daemon) return;
    for (int s = 0; s < 2; s++) {
        if (!h_pinned[s]) continue;
        if (is_registered) cudaHostUnregister(h_pinned[s]);
        if (is_mmap) ::munmap(h_pinned[s], h_pinned_cap);
        else cudaFreeHost(h_pinned[s]);
        h_pinned[s] = nullptr;
    }
}

void write_all_parallel(const WriteJob& j, bool& err) {
    if (!j.sink.archive_path.empty()) {
        size_t n = j.tu_off.size();
        std::vector<const uint8_t*> ptrs(n);
        std::vector<size_t> sizes(n);
        for (size_t i = 0; i < n; i++) {
            ptrs[i] = j.base_ptr + j.tu_off[i];
            sizes[i] = j.tu_size[i];
        }
        if (!write_gnu_ar_archive(j.sink.archive_path, j.sink.rel_names, ptrs, sizes, j.append_archive)) {
            err = true;
        }
        return;
    }

    const bool fast_notrunc = (j.precreated && j.sink.dir_fd >= 0);
    auto write_one = [&](size_t i) -> bool {
        int fd = -1;
        if (fast_notrunc && i < j.sink.rel_names.size()) {
            fd = ::openat(j.sink.dir_fd, j.sink.rel_names[i].c_str(), O_WRONLY, 0644);
        }
        if (fd < 0) {
            fd = (j.sink.dir_fd >= 0 && i < j.sink.rel_names.size())
                     ? ::openat(j.sink.dir_fd, j.sink.rel_names[i].c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644)
                     : ::open(j.sink.paths[i].c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
        }
        if (fd < 0) { fprintf(stderr, "gpucc: failed to write %s\n", j.sink.paths[i].c_str()); return false; }
        const uint8_t* p = j.base_ptr + j.tu_off[i];
        size_t sz = j.tu_size[i], done = 0;
        while (done < sz) {
            ssize_t w = ::write(fd, p + done, sz - done);
            if (w <= 0) { ::close(fd); return false; }
            done += (size_t)w;
        }
        ::close(fd);
        return true;
    };
    size_t n = j.sink.paths.size();
    if (n <= 2) {
        for (size_t i = 0; i < n; i++) if (!write_one(i)) { err = true; return; }
        return;
    }
    if (fast_notrunc || n < 64) {
        std::atomic<bool> ok{true};
        global_vfs_pool().parallel_for(n, [&](size_t i) {
            if (!write_one(i)) ok.store(false, std::memory_order_relaxed);
        }, 2);
        if (!ok.load()) err = true;
        return;
    }
    unsigned nthr = std::thread::hardware_concurrency();
    if (nthr > 6) nthr = 6;
    if (nthr < 2) nthr = 2;
    if (nthr > n) nthr = (unsigned)n;
    std::atomic<size_t> next_i{0};
    std::atomic<bool> ok{true};
    std::vector<std::thread> ths;
    ths.reserve(nthr);
    for (unsigned t = 0; t < nthr; t++) {
        ths.emplace_back([&]() {
            while (true) {
                size_t i = next_i.fetch_add(1, std::memory_order_relaxed);
                if (i >= n) break;
                if (!write_one(i)) ok = false;
            }
        });
    }
    for (auto& th : ths) th.join();
    if (!ok.load()) err = true;
}
