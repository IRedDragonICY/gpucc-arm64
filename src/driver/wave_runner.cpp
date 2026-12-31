#include "driver/wave_runner.hpp"
#include "core/compiler_api.hpp"
#include "core/dev_utils.cuh"
#include "daemon/daemon_state.hpp"
#include "driver/linker.hpp"
#include "driver/output_writer.hpp"
#include "host/vfs/vfs_builder.hpp"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <string>
#include <thread>
#include <unistd.h>
#include <unordered_map>
#include <vector>

namespace {

using Clock = std::chrono::high_resolution_clock;

struct VfsSetupResult {
    GpuVfs vfs{};
    MultiPchPlan pch_plan;
    std::vector<int32_t> all_tu_fids;
    std::vector<uint64_t> tu_tail_weights;
    bool vfs_tier1_hit = false;
    bool have_tracking = false;
    uint64_t cur_pch_sig_lo = 0;
    uint64_t cur_pch_sig_hi = 0;
    double host_vfs_ms = 0.0;
};

uint32_t compute_max_pchs(const CliOpts& opt, DaemonState* daemon, bool enable_pch) {
    if (!enable_pch) return 0u;
    bool high_vram = daemon ? (gpu_dev_info().vram_bytes >= (20ULL << 30)) : true;
    size_t n_in = opt.inputs.size();
    uint32_t max_pchs = 4u;
    if (n_in >= 400)      max_pchs = high_vram ? 20u : 12u;
    else if (n_in >= 128) max_pchs = 8u;
    if (const char* env_pchs = getenv("GPUCC_MAX_PCHS")) {
        int v = atoi(env_pchs);
        if (v >= 0 && v <= 32) max_pchs = (uint32_t)v;
    }
    return max_pchs;
}

void build_daemon_keys(
    const CliOpts& opt, bool enable_pch, uint32_t max_pchs,
    std::string& env_key, std::string& req_key)
{
    char cwdbuf[4096];
    std::string cwd = ::getcwd(cwdbuf, sizeof(cwdbuf)) ? cwdbuf : ".";
    env_key.reserve(1024);
    env_key.append(cwd); env_key.push_back('\0');
    env_key.append(std::to_string(opt.compile_flags)); env_key.push_back('\0');
    env_key.push_back(opt.is_c11 ? '1' : '0');
    env_key.push_back(opt.nostdinc ? '1' : '0');
    env_key.push_back('\0');
    env_key.append(opt.builtin_inc); env_key.push_back('\0');
    for (const auto& s : opt.inc_dirs) { env_key.append("I:"); env_key.append(s); env_key.push_back('\0'); }
    for (const auto& s : opt.defines) { env_key.append("D:"); env_key.append(s); env_key.push_back('\0'); }
    for (const auto& s : opt.force_includes) { env_key.append("F:"); env_key.append(s); env_key.push_back('\0'); }

    req_key.reserve(env_key.size() + opt.inputs.size() * 64 + 64);
    req_key.append(env_key);
    req_key.push_back(enable_pch ? 'P' : 'N');
    req_key.push_back(getenv("GPUCC_NO_COMP_PCH") ? 'S' : 'C');
    req_key.append(std::to_string(max_pchs)); req_key.push_back('\0');
    for (const auto& s : opt.inputs) { req_key.append(s); req_key.push_back('\0'); }
}

bool setup_vfs_and_snapshot(
    const CliOpts& opt,
    DaemonState* daemon,
    bool enable_pch,
    uint32_t max_pchs,
    std::thread& cuda_init_thr,
    Clock::time_point& wall_t0,
    VfsSetupResult& res)
{
    auto t0 = Clock::now();
    std::string env_key, req_key;
    if (daemon) {
        daemon->release_big_gpu_pools_if_low_vram(opt.inputs.size());
        build_daemon_keys(opt, enable_pch, max_pchs, env_key, req_key);
    }

    if (daemon && daemon->vfs_snap.valid && daemon->vfs_snap.req_key == req_key &&
        daemon->vfs_snap.validate_disk_unchanged())
    {
        res.vfs_tier1_hit   = true;
        res.vfs             = daemon->vfs_snap.cached_vfs;
        res.all_tu_fids     = daemon->vfs_snap.cached_tu_fids;
        res.tu_tail_weights = daemon->vfs_snap.cached_tu_weights;
        res.pch_plan        = daemon->vfs_snap.cached_pch_plan;
        res.cur_pch_sig_lo  = daemon->vfs_snap.pch_sig_lo;
        res.cur_pch_sig_hi  = daemon->vfs_snap.pch_sig_hi;
        if (getenv("GPUCC_TRACE")) {
            fprintf(stderr, "[TRACE-VFS] Daemon Tier-1 VRAM VFS+Pass0 cache HIT (%zu files, %zu dirs validated)\n",
                    daemon->vfs_snap.tracked_files.size(), daemon->vfs_snap.tracked_dirs.size());
            fflush(stderr);
        }
    } else {
        if (daemon) daemon->vfs_snap.invalidate();
        HostVfsBuilder vfs_b;
        res.all_tu_fids = vfs_b.build_host(
            opt.inputs, opt.inc_dirs, opt.builtin_inc, opt.defines,
            opt.force_includes, opt.nostdinc, opt.compile_flags, opt.is_c11,
            enable_pch ? &res.pch_plan : nullptr, max_pchs,
            daemon ? &daemon->vfs_cache : nullptr);
        if (res.all_tu_fids.empty() && !opt.inputs.empty()) {
            return false;
        }
        if (res.all_tu_fids.size() > opt.batch_size) {
            vfs_b.compute_tu_tail_weights(res.all_tu_fids, res.tu_tail_weights);
        }

        // Join background CUDA init thread right before H2D upload
        if (cuda_init_thr.joinable()) {
            cuda_init_thr.join();
            wall_t0 = Clock::now();
            t0 = wall_t0;
        }

        std::vector<VfsTrackedFile> tracked_files;
        std::vector<VfsTrackedDir>  tracked_dirs;
        if (daemon) {
            gpu_frontend_invalidate_pp_cache();
            res.have_tracking = vfs_b.collect_tracking_and_pch_sig(
                env_key, res.pch_plan, tracked_files, tracked_dirs, res.cur_pch_sig_lo, res.cur_pch_sig_hi);
        }
        vfs_b.upload_to_gpu(res.vfs, daemon ? &daemon->vfs_slab : nullptr);
        if (daemon && res.have_tracking) {
            daemon->vfs_snap.req_key           = req_key;
            daemon->vfs_snap.tracked_files     = std::move(tracked_files);
            daemon->vfs_snap.tracked_dirs      = std::move(tracked_dirs);
            daemon->vfs_snap.cached_vfs        = res.vfs;
            daemon->vfs_snap.cached_tu_fids    = res.all_tu_fids;
            daemon->vfs_snap.cached_tu_weights = res.tu_tail_weights;
            daemon->vfs_snap.cached_pch_plan   = res.pch_plan;
            daemon->vfs_snap.pch_sig_lo        = res.cur_pch_sig_lo;
            daemon->vfs_snap.pch_sig_hi        = res.cur_pch_sig_hi;
            daemon->vfs_snap.valid             = true;
        }
    }

    auto t1 = Clock::now();
    res.host_vfs_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
    return true;
}

const GpuPchContext* setup_multi_pch(
    const CliOpts& opt,
    DaemonState* daemon,
    bool enable_pch,
    const VfsSetupResult& vfs_res,
    GpuPchContext& local_pch_ctx,
    double& pch_build_ms)
{
    pch_build_ms = 0.0;
    if (!enable_pch || vfs_res.pch_plan.synth_fids.empty()) return nullptr;

    if (daemon && (vfs_res.vfs_tier1_hit || vfs_res.have_tracking)) {
        bool pch_sig_match = daemon->cached_pch_valid &&
                             daemon->cached_pch.num_pchs == vfs_res.pch_plan.synth_fids.size() &&
                             daemon->cached_pch_sig_lo == vfs_res.cur_pch_sig_lo &&
                             daemon->cached_pch_sig_hi == vfs_res.cur_pch_sig_hi;
        if (vfs_res.vfs_tier1_hit && pch_sig_match) {
            if (getenv("GPUCC_TRACE")) {
                fprintf(stderr, "[TRACE-PCH] Daemon Tier-1 VRAM PCH cache HIT (%u PCHs, 0.00ms!)\n",
                        daemon->cached_pch.num_pchs);
                fflush(stderr);
            }
            return &daemon->cached_pch;
        }
        if (pch_sig_match) {
            gpu_pp_refresh_pch_states(vfs_res.vfs, vfs_res.pch_plan.synth_fids, pch_build_ms);
            if (getenv("GPUCC_TRACE")) {
                fprintf(stderr, "[TRACE-PCH] Daemon Tier-2 VRAM PCH cache HIT (%u PCHs, refresh=%.2fms!)\n",
                        daemon->cached_pch.num_pchs, pch_build_ms);
                fflush(stderr);
            }
            return &daemon->cached_pch;
        }
        if (daemon->cached_pch_valid) {
            gpu_release_multi_pch(daemon->cached_pch);
            daemon->cached_pch_valid = false;
        }
        gpu_build_multi_pch(vfs_res.vfs, vfs_res.pch_plan.synth_fids, opt.compile_flags,
                            daemon->cached_pch, pch_build_ms);
        daemon->cached_pch_sig_lo = vfs_res.cur_pch_sig_lo;
        daemon->cached_pch_sig_hi = vfs_res.cur_pch_sig_hi;
        daemon->cached_pch_valid  = (daemon->cached_pch.num_pchs > 0);
        return daemon->cached_pch_valid ? &daemon->cached_pch : nullptr;
    }

    gpu_build_multi_pch(vfs_res.vfs, vfs_res.pch_plan.synth_fids, opt.compile_flags,
                        local_pch_ctx, pch_build_ms);
    return (local_pch_ctx.num_pchs > 0) ? &local_pch_ctx : nullptr;
}

// Tail-Wave Scheduling (multi-wave builds):
// Place lightest/purest TUs in final wave and interleave heavier/top_asm TUs across Waves 0..W-2.
std::vector<uint32_t> build_tail_wave_order(
    uint32_t total_tus, uint32_t batch_size, uint32_t num_waves,
    const std::vector<uint64_t>& tu_tail_weights)
{
    std::vector<uint32_t> wave_order(total_tus);
    for (uint32_t i = 0; i < total_tus; i++) wave_order[i] = i;
    if (num_waves <= 1 || getenv("GPUCC_NO_TAIL_SCHED") || tu_tail_weights.size() != total_tus) {
        return wave_order;
    }

    std::vector<uint32_t> sorted_idx(total_tus);
    for (uint32_t i = 0; i < total_tus; i++) sorted_idx[i] = i;
    std::sort(sorted_idx.begin(), sorted_idx.end(), [&](uint32_t a, uint32_t b) {
        if (tu_tail_weights[a] != tu_tail_weights[b]) return tu_tail_weights[a] > tu_tail_weights[b];
        return a < b;
    });
    uint32_t early_waves = num_waves - 1;
    uint32_t early_cnt   = early_waves * batch_size;
    uint32_t last_cnt    = total_tus - early_cnt;
    for (uint32_t i = 0; i < last_cnt; i++) {
        wave_order[early_cnt + i] = sorted_idx[early_cnt + i];
    }
    std::vector<uint32_t> w_fill(early_waves, 0);
    for (uint32_t r = 0; r < early_cnt; r++) {
        uint32_t w = r % early_waves;
        wave_order[w * batch_size + w_fill[w]++] = sorted_idx[r];
    }
    return wave_order;
}

void print_compile_profile(
    const CompileProfile& tot, uint32_t num_waves,
    double pch_build_ms, uint32_t npchs, bool is_daemon)
{
    double gpu_total = pch_build_ms + tot.gpu_preprocess_ms + tot.gpu_lex_dfa_ms + tot.gpu_lex_tok_ms +
                       tot.gpu_struct_idx_ms + tot.gpu_decl_pass_ms + tot.gpu_func_sort_ms +
                       tot.gpu_func_parse_ir_ms + tot.gpu_ir_opt_regalloc_ms +
                       tot.gpu_x86_lower_ms + tot.gpu_elf_build_ms;
    printf("[gpucc profile] Arch=D TUs=%u Waves=%u Funcs=%u Tokens=%u PP=%.2fMB Code=%.1fKB%s%s\n",
           tot.total_tus, num_waves, tot.total_funcs, tot.total_tokens,
           tot.total_pp_bytes / 1048576.0, tot.total_code_bytes / 1024.0,
           npchs ? " [Multi-PCH]" : "",
           is_daemon ? " [Daemon]" : "");
    if (npchs > 0) {
        printf("  HostVFS+H2D=%.2fms | PCH(%u)=%.2fms | PP=%.2fms | DFA=%.2fms | Tok=%.2fms | Idx=%.2fms | Decl=%.2fms | Sort=%.2fms | ParseIR=%.2fms | OptRA=%.2fms | Lower=%.2fms | ELF=%.2fms | D2H=%.2fms | Disk=%.2fms\n",
               tot.host_vfs_ms, npchs, pch_build_ms, tot.gpu_preprocess_ms, tot.gpu_lex_dfa_ms, tot.gpu_lex_tok_ms,
               tot.gpu_struct_idx_ms, tot.gpu_decl_pass_ms, tot.gpu_func_sort_ms,
               tot.gpu_func_parse_ir_ms, tot.gpu_ir_opt_regalloc_ms, tot.gpu_x86_lower_ms,
               tot.gpu_elf_build_ms, tot.d2h_ms, tot.host_write_ms);
    } else {
        printf("  HostVFS+H2D=%.2fms | PP=%.2fms | DFA=%.2fms | Tok=%.2fms | Idx=%.2fms | Decl=%.2fms | Sort=%.2fms | ParseIR=%.2fms | OptRA=%.2fms | Lower=%.2fms | ELF=%.2fms | D2H=%.2fms | Disk=%.2fms\n",
               tot.host_vfs_ms, tot.gpu_preprocess_ms, tot.gpu_lex_dfa_ms, tot.gpu_lex_tok_ms,
               tot.gpu_struct_idx_ms, tot.gpu_decl_pass_ms, tot.gpu_func_sort_ms,
               tot.gpu_func_parse_ir_ms, tot.gpu_ir_opt_regalloc_ms, tot.gpu_x86_lower_ms,
               tot.gpu_elf_build_ms, tot.d2h_ms, tot.host_write_ms);
    }
    printf("  GPU_Total=%.2fms | Wall_Total=%.2fms\n", gpu_total, tot.total_wall_ms);
}

} // namespace

int run_compile(const CliOpts& opt, DaemonState* daemon) {
    int out_dir_fd = -1;
    if (!opt.out_dir.empty() && opt.emit_archive.empty()) {
        out_dir_fd = ::open(opt.out_dir.c_str(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (out_dir_fd < 0) {
            std::error_code ec;
            std::filesystem::create_directories(opt.out_dir, ec);
            out_dir_fd = ::open(opt.out_dir.c_str(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        }
    }

    std::unordered_map<std::string, int> stem_counts;
    stem_counts.reserve(opt.inputs.size() * 2 + 16);
    for (const auto& p : opt.inputs) stem_counts[fast_stem(p)]++;

    // Cold-start overlap: initialize CUDA context in background in parallel with HostVfsBuilder
    std::thread cuda_init_thr;
    if (!daemon) {
        cuda_init_thr = std::thread([]() {
            cudaFree(0);
            CUDA_CHECK(cudaDeviceSetLimit(cudaLimitStackSize, 49152));
            (void)gpu_dev_info();
        });
    }

    auto wall_t0 = Clock::now();
    CompileProfile tot{};
    tot.total_tus = (uint32_t)opt.inputs.size();

    bool enable_pch = (opt.inputs.size() >= 16 && getenv("GPUCC_NO_PCH") == nullptr);
    uint32_t max_pchs = compute_max_pchs(opt, daemon, enable_pch);

    VfsSetupResult vfs_res;
    if (!setup_vfs_and_snapshot(opt, daemon, enable_pch, max_pchs, cuda_init_thr, wall_t0, vfs_res)) {
        if (cuda_init_thr.joinable()) cuda_init_thr.join();
        if (out_dir_fd >= 0) ::close(out_dir_fd);
        return 1;
    }
    tot.host_vfs_ms = vfs_res.host_vfs_ms;

    uint32_t total_tus = (uint32_t)vfs_res.all_tu_fids.size();
    uint32_t num_waves = (total_tus + opt.batch_size - 1) / opt.batch_size;
    std::vector<uint32_t> wave_order = build_tail_wave_order(
        total_tus, opt.batch_size, num_waves, vfs_res.tu_tail_weights);

    std::vector<std::string> all_out_paths(total_tus);
    std::vector<std::string> all_rel_names(total_tus);
    for (uint32_t pos = 0; pos < total_tus; pos++) {
        uint32_t orig_idx = wave_order[pos];
        bool dup = stem_counts[fast_stem(opt.inputs[orig_idx])] > 1;
        if (total_tus == 1 && !opt.out_file.empty()) {
            all_out_paths[pos] = opt.out_file;
            all_rel_names[pos] = fast_stem(opt.out_file) + ".o";
        } else {
            make_obj_names(opt.inputs[orig_idx], opt.out_dir, orig_idx, dup,
                           all_out_paths[pos], all_rel_names[pos]);
        }
    }

    OutdirPrecreator precreator;
    if (!opt.out_dir.empty() && opt.emit_archive.empty() && out_dir_fd >= 0 && total_tus >= 32) {
        precreator.start(out_dir_fd, all_rel_names, opt.batch_size, num_waves);
    }

    PinnedBufferMgr pin_mgr;
    if (daemon) {
        pin_mgr.init_daemon(daemon->h_pinned[0], daemon->h_pinned[1], daemon->h_pinned_cap);
    } else {
        pin_mgr.init_cold(total_tus, opt.batch_size, num_waves);
    }

    GpuPchContext local_pch_ctx;
    double pch_build_ms = 0.0;
    const GpuPchContext* active_pch = setup_multi_pch(
        opt, daemon, enable_pch, vfs_res, local_pch_ctx, pch_build_ms);

    int8_t* d_tu_pch_id = nullptr;
    if (active_pch && active_pch->num_pchs > 0) {
        if (daemon) d_tu_pch_id = daemon->ensure_d_pch_id(opt.batch_size);
        else CUDA_CHECK(cudaMalloc(&d_tu_pch_id, opt.batch_size));
    }

    TuDesc* d_tus = nullptr;
    if (daemon) d_tus = daemon->ensure_d_tus(opt.batch_size);
    else CUDA_CHECK(cudaMalloc(&d_tus, sizeof(TuDesc) * opt.batch_size));

    TokenStreamSoA local_ts{};
    TokenStreamSoA& ts = daemon ? daemon->ts : local_ts;

    std::thread writer_thr;
    bool writer_err = false;
    double async_wait_ms = 0.0;
    bool do_trace = (getenv("GPUCC_TRACE") != nullptr);

    for (uint32_t w = 0; w < num_waves; w++) {
        auto tw_s0 = Clock::now();
        uint32_t w_start = w * opt.batch_size;
        uint32_t w_count = (w_start + opt.batch_size <= total_tus) ? opt.batch_size : (total_tus - w_start);
        int slot = (int)(w & 1);

        std::vector<TuDesc> h_tus(w_count);
        for (uint32_t i = 0; i < w_count; i++) {
            uint32_t orig_idx = wave_order[w_start + i];
            memset(&h_tus[i], 0, sizeof(TuDesc));
            h_tus[i].tu_id = i;
            h_tus[i].vfs_file_id = vfs_res.all_tu_fids[orig_idx];
        }
        CUDA_CHECK(cudaMemcpy(d_tus, h_tus.data(), sizeof(TuDesc) * w_count, cudaMemcpyHostToDevice));
        if (d_tu_pch_id) {
            std::vector<int8_t> h_pch_ids(w_count);
            for (uint32_t i = 0; i < w_count; i++) h_pch_ids[i] = vfs_res.pch_plan.tu_pch_id[wave_order[w_start + i]];
            CUDA_CHECK(cudaMemcpy(d_tu_pch_id, h_pch_ids.data(), w_count, cudaMemcpyHostToDevice));
        }
        auto tw_s1 = Clock::now();

        CompileProfile wp{};
        gpu_run_frontend(vfs_res.vfs, d_tus, w_count, ts, wp, d_tu_pch_id);
        auto tw_s2 = Clock::now();

        CompiledObjResult obj_out;
        if (daemon) {
            obj_out.pinned_buf = pin_mgr.h_pinned[slot];
            obj_out.pinned_cap = pin_mgr.h_pinned_cap;
        } else {
            obj_out.start_bg_pin = [&]() { pin_mgr.launch_bg_reg(); };
            obj_out.ensure_pinned_ready = [&, slot](uint8_t*& pbuf, size_t& pcap) {
                pin_mgr.join();
                pbuf = pin_mgr.h_pinned[slot];
                pcap = pin_mgr.h_pinned[slot] ? pin_mgr.h_pinned_cap : 0;
            };
        }

        gpu_run_backend_arch_d(ts, d_tus, w_count, wp, obj_out, opt.compile_flags,
                               (active_pch && active_pch->num_pchs) ? active_pch : nullptr, d_tu_pch_id);
        auto tw_s3 = Clock::now();

        double this_join_ms = 0.0;
        if (writer_thr.joinable()) {
            auto twj0 = Clock::now();
            writer_thr.join();
            auto twj1 = Clock::now();
            this_join_ms = std::chrono::duration<double, std::milli>(twj1 - twj0).count();
            async_wait_ms += this_join_ms;
        }
        if (do_trace) {
            double h2d_ms = std::chrono::duration<double, std::milli>(tw_s1 - tw_s0).count();
            double fe_w   = std::chrono::duration<double, std::milli>(tw_s2 - tw_s1).count();
            double fe_g   = wp.gpu_preprocess_ms + wp.gpu_lex_dfa_ms + wp.gpu_lex_tok_ms + wp.gpu_struct_idx_ms;
            double be_w   = std::chrono::duration<double, std::milli>(tw_s3 - tw_s2).count();
            double be_g   = wp.gpu_decl_pass_ms + wp.gpu_func_sort_ms + wp.gpu_func_parse_ir_ms +
                            wp.gpu_ir_opt_regalloc_ms + wp.gpu_x86_lower_ms + wp.gpu_elf_build_ms + wp.d2h_ms;
            fprintf(stderr, "[TRACE-WAVE %u] tus=%u h2d=%.2fms | FE_wall=%.2f FE_gpu=%.2f (gap=%.2fms) | BE_wall=%.2f BE_gpu+d2h=%.2f (gap=%.2fms) | join=%.2fms\n",
                    w, w_count, h2d_ms, fe_w, fe_g, fe_w - fe_g, be_w, be_g, be_w - be_g, this_join_ms);
            fflush(stderr);
        }

        auto tw0 = Clock::now();
        bool wave_precreated = precreator.wait_wave(w);
        OutputSink sink;
        sink.dir_fd = (total_tus == 1 && !opt.out_file.empty()) ? -1 : out_dir_fd;
        sink.archive_path = opt.emit_archive;
        sink.paths.resize(w_count);
        sink.rel_names.resize(w_count);
        for (uint32_t i = 0; i < w_count; i++) {
            sink.paths[i] = all_out_paths[w_start + i];
            sink.rel_names[i] = all_rel_names[w_start + i];
        }
        bool append_ar = (w > 0);

        if (obj_out.async_finalize_and_write) {
            auto fn = std::move(obj_out.async_finalize_and_write);
            if (num_waves > 1) {
                writer_thr = std::thread([fn = std::move(fn), sink = std::move(sink), append_ar, &writer_err]() {
                    if (!fn(sink, append_ar)) writer_err = true;
                });
            } else {
                if (!fn(sink, append_ar)) {
                    precreator.join_all();
                    pin_mgr.join();
                    if (out_dir_fd >= 0) ::close(out_dir_fd);
                    return 1;
                }
            }
        } else {
            WriteJob job;
            bool used_pinned = (obj_out.pinned_buf && obj_out.total_bytes > 0 &&
                                obj_out.total_bytes <= obj_out.pinned_cap && obj_out.elf_buf.empty());
            if (used_pinned) {
                job.base_ptr = obj_out.pinned_buf;
            } else {
                job.fallback_buf = std::move(obj_out.elf_buf);
                job.base_ptr = job.fallback_buf.data();
            }
            job.tu_off  = std::move(obj_out.tu_off);
            job.tu_size = std::move(obj_out.tu_size);
            job.sink    = std::move(sink);
            job.append_archive = append_ar;
            job.precreated = wave_precreated;

            if (num_waves > 1) {
                writer_thr = std::thread([j = std::move(job), &writer_err]() {
                    write_all_parallel(j, writer_err);
                });
            } else {
                bool e1 = false;
                write_all_parallel(job, e1);
                if (e1) {
                    precreator.join_all();
                    pin_mgr.join();
                    if (out_dir_fd >= 0) ::close(out_dir_fd);
                    return 1;
                }
            }
        }
        auto tw1 = Clock::now();
        wp.host_write_ms = std::chrono::duration<double, std::milli>(tw1 - tw0).count();

        tot.gpu_preprocess_ms      += wp.gpu_preprocess_ms;
        tot.gpu_lex_dfa_ms         += wp.gpu_lex_dfa_ms;
        tot.gpu_lex_tok_ms         += wp.gpu_lex_tok_ms;
        tot.gpu_struct_idx_ms      += wp.gpu_struct_idx_ms;
        tot.gpu_decl_pass_ms       += wp.gpu_decl_pass_ms;
        tot.gpu_func_sort_ms       += wp.gpu_func_sort_ms;
        tot.gpu_func_parse_ir_ms   += wp.gpu_func_parse_ir_ms;
        tot.gpu_ir_opt_regalloc_ms += wp.gpu_ir_opt_regalloc_ms;
        tot.gpu_x86_lower_ms       += wp.gpu_x86_lower_ms;
        tot.gpu_elf_build_ms       += wp.gpu_elf_build_ms;
        tot.d2h_ms                 += wp.d2h_ms;
        tot.host_write_ms          += wp.host_write_ms;
        tot.total_funcs            += wp.total_funcs;
        tot.total_tokens           += wp.total_tokens;
        tot.total_pp_bytes         += wp.total_pp_bytes;
        tot.total_code_bytes       += wp.total_code_bytes;
    }

    if (writer_thr.joinable()) {
        auto tw0 = Clock::now();
        writer_thr.join();
        auto tw1 = Clock::now();
        async_wait_ms += std::chrono::duration<double, std::milli>(tw1 - tw0).count();
    }
    precreator.join_all();
    if (out_dir_fd >= 0) ::close(out_dir_fd);
    tot.host_write_ms += async_wait_ms;
    if (writer_err) {
        pin_mgr.join();
        return 1;
    }

    auto wall_t1 = Clock::now();
    tot.total_wall_ms = std::chrono::duration<double, std::milli>(wall_t1 - wall_t0).count();

    if (opt.profile) {
        uint32_t npchs = active_pch ? active_pch->num_pchs : 0u;
        print_compile_profile(tot, num_waves, pch_build_ms, npchs, daemon != nullptr);
    }

    fflush(stdout);
    fflush(stderr);

    if (daemon) {
        if (local_pch_ctx.num_pchs > 0) gpu_release_multi_pch(local_pch_ctx);
        return 0;
    }

    if (!getenv("GPUCC_CLEAN_EXIT")) {
        _exit(0);
    }

    pin_mgr.release_cold();
    if (local_ts.d_src) cudaFree(local_ts.d_src);
    if (local_ts.d_kind) {
        cudaFree(local_ts.d_kind); cudaFree(local_ts.d_off); cudaFree(local_ts.d_len); cudaFree(local_ts.d_val);
        cudaFree(local_ts.d_flags); cudaFree(local_ts.d_match); cudaFree(local_ts.d_depth); cudaFree(local_ts.d_line);
    }
    if (d_tu_pch_id) cudaFree(d_tu_pch_id);
    gpu_release_multi_pch(local_pch_ctx);
    cudaFree(d_tus);
    gpu_arch_d_release_pool();
    gpu_frontend_release_cache();
    HostVfsBuilder::free_gpu(vfs_res.vfs);
    return 0;
}

int run_compile_and_link(const CliOpts& opt, DaemonState* daemon) {
    bool auto_link = !opt.compile_only && opt.out_dir.empty() && opt.emit_archive.empty() &&
                     !has_suffix(opt.out_file, ".o");
    if (!auto_link) {
        return run_compile(opt, daemon);
    }

    static std::atomic<uint64_t> link_seq{0};
    std::string tmp_dir = "/tmp/gpucc_link_" + std::to_string(::getpid()) + "_" +
                          std::to_string(link_seq.fetch_add(1, std::memory_order_relaxed));
    CliOpts comp_opt = opt;
    comp_opt.compile_only = true;
    comp_opt.out_file.clear();
    comp_opt.out_dir = tmp_dir;

    bool had_clean_exit = (getenv("GPUCC_CLEAN_EXIT") != nullptr);
    if (!daemon && !had_clean_exit) setenv("GPUCC_CLEAN_EXIT", "1", 1);
    int rc = run_compile(comp_opt, daemon);
    if (!daemon && !had_clean_exit) unsetenv("GPUCC_CLEAN_EXIT");

    if (rc == 0) {
        std::unordered_map<std::string, int> stem_counts;
        for (const auto& p : comp_opt.inputs) stem_counts[fast_stem(p)]++;
        std::vector<std::string> objs;
        objs.reserve(comp_opt.inputs.size());
        for (uint32_t i = 0; i < (uint32_t)comp_opt.inputs.size(); i++) {
            std::string full, rel;
            make_obj_names(comp_opt.inputs[i], tmp_dir, i, stem_counts[fast_stem(comp_opt.inputs[i])] > 1, full, rel);
            objs.push_back(std::move(full));
        }

        std::string exe_out = opt.out_file.empty() ? "a.out" : opt.out_file;
        rc = run_host_linker(objs, opt.link_inputs, exe_out, opt.link_flags);
    }

    std::error_code ec;
    std::filesystem::remove_all(tmp_dir, ec);
    if (!daemon && !had_clean_exit) _exit(rc);
    return rc;
}
