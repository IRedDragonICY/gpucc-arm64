#pragma once
#include "core/compiler_api.hpp"
#include "daemon/daemon_link_cache.hpp"
#include "driver/gpu_link_bridge.hpp"
#include "host/vfs/vfs_cache.hpp"
#include <cstddef>
#include <cstdint>

// Persistent GPU + Host State for Resident Daemon Mode
struct DaemonState {
    DaemonVfsCache    vfs_cache;
    PersistentVfsSlab vfs_slab;
    DaemonVfsSnapshot vfs_snap;
    GpuPchContext     cached_pch;
    uint64_t          cached_pch_sig_lo = 0;
    uint64_t          cached_pch_sig_hi = 0;
    bool              cached_pch_valid = false;
    TokenStreamSoA    ts{};
    TuDesc*           d_tus = nullptr;
    size_t            d_tus_cap = 0;
    int8_t*           d_tu_pch_id = nullptr;
    size_t            d_pch_id_cap = 0;
    uint8_t*          h_pinned[2] = {nullptr, nullptr};
    size_t            h_pinned_cap = 0;
    size_t            last_big_tus = 0;
    GpuDiagRec*       d_diag_recs = nullptr;
    uint32_t*         d_diag_cnt = nullptr;

    // Persistent In-VRAM Compile->Link Arena & External Object/Archive VRAM Cache
    VramLinkArena     link_arena;
    DaemonLinkCache   link_cache;

    void invalidate_vram_caches();
    void init_once();
    void release_big_gpu_pools_if_low_vram(size_t num_tus);
    TuDesc* ensure_d_tus(size_t n);
    int8_t* ensure_d_pch_id(size_t n);
    GpuDiagArena ensure_diag_arena();
};
