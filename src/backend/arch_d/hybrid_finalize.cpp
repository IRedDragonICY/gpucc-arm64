#include "backend/arch_d/hybrid_finalize.hpp"
#include "host/asm/inproc_asm.hpp"
#include "host/elf/ar_writer.hpp"
#include "host/elf/elf_merge.hpp"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <string_view>
#include <thread>
#include <unistd.h>
#include <unordered_set>

namespace arch_d {
namespace {

struct WaveFinalizeState {
    uint32_t num_tus = 0;
    const uint8_t* pinned_ptr = nullptr;
    std::vector<uint8_t> owned_elf_buf;
    std::vector<uint32_t> tu_off;
    std::vector<uint32_t> tu_size;
    std::vector<uint8_t> tu_mode; // 0=pure GPU, 1=mini-GAS+merge, 2=full GAS
    host_asm::MiniGasWavePack mini_pack;
    std::vector<host_asm::TuAsmInput> full_inputs;
    std::shared_ptr<std::vector<char>> lazy_pch_src;
};

struct HybridStats {
    std::atomic<size_t> zero_as{0};
    std::atomic<size_t> hybrid{0};
    std::atomic<size_t> tot_fns{0};
    std::atomic<size_t> as_fns{0};
    std::atomic<uint64_t> max_as_us{0};
    std::atomic<uint64_t> max_inp_us{0};
};

struct WorkerScratch {
    std::vector<uint8_t>  inproc_obj, gas_obj, tmp_obj, merged_obj;
    std::vector<uint32_t> all_fns, inproc_fns, gas_fns, inproc_aliases, gas_aliases;
};

bool write_tu_file(const OutputSink& sink, uint32_t t, const uint8_t* data, size_t sz) {
    int fd = (sink.dir_fd >= 0 && t < sink.rel_names.size())
                 ? ::openat(sink.dir_fd, sink.rel_names[t].c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644)
                 : ::open(sink.paths[t].c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return false;
    size_t done = 0;
    while (done < sz) {
        ssize_t w = ::write(fd, data + done, sz - done);
        if (w <= 0) { ::close(fd); return false; }
        done += (size_t)w;
    }
    ::close(fd);
    return true;
}

bool finalize_one_mini_tu(
    const WaveFinalizeState& st,
    const host_asm::MiniTuSlice& sl,
    const uint8_t* base_elf,
    bool allow_inproc,
    bool do_trace,
    HybridStats& stats,
    WorkerScratch& ws)
{
    const char* sp = st.mini_pack.strs.data();
    const size_t ssz = st.mini_pack.strs.size();
    auto tj0 = do_trace ? std::chrono::high_resolution_clock::now() : std::chrono::high_resolution_clock::time_point{};
    if (do_trace) stats.tot_fns.fetch_add(sl.func_cnt, std::memory_order_relaxed);

    bool need_inproc = false;
    bool need_gas = (sl.top_asm_len > 0);
    ws.inproc_fns.clear();
    ws.gas_fns.clear();
    ws.inproc_aliases.clear();
    ws.gas_aliases.clear();

    if (allow_inproc && sl.func_cnt > 0) {
        ws.all_fns.resize(sl.func_cnt);
        for (uint32_t fi = 0; fi < sl.func_cnt; fi++) ws.all_fns[fi] = fi;
        for (uint32_t ai = 0; ai < sl.alias_cnt; ai++) ws.inproc_aliases.push_back(ai);
        ws.inproc_obj.clear();
        if (host_asm::assemble_mini_funcs_inproc(st.mini_pack, sl, ws.all_fns, ws.inproc_aliases, ws.inproc_obj)) {
            need_inproc = true;
            if (do_trace) {
                if (!need_gas) stats.zero_as.fetch_add(1, std::memory_order_relaxed);
                else stats.hybrid.fetch_add(1, std::memory_order_relaxed);
            }
        } else {
            ws.inproc_aliases.clear();
            for (uint32_t fi = 0; fi < sl.func_cnt; fi++) {
                const auto& fd = st.mini_pack.funcs[sl.func_off + fi];
                if (host_asm::can_assemble_mini_func_inproc(st.mini_pack, fd)) ws.inproc_fns.push_back(fi);
                else ws.gas_fns.push_back(fi);
            }
            need_inproc = !ws.inproc_fns.empty();
            need_gas = (!ws.gas_fns.empty() || sl.top_asm_len > 0);
            if (do_trace) {
                stats.as_fns.fetch_add(ws.gas_fns.size(), std::memory_order_relaxed);
                if (need_inproc && need_gas) stats.hybrid.fetch_add(1, std::memory_order_relaxed);
            }
            if (sl.alias_cnt > 0) {
                if (!need_inproc) {
                    for (uint32_t ai = 0; ai < sl.alias_cnt; ai++) ws.gas_aliases.push_back(ai);
                } else {
                    std::unordered_set<std::string_view> inp_names;
                    for (uint32_t fi : ws.inproc_fns) {
                        const auto& fd = st.mini_pack.funcs[sl.func_off + fi];
                        if ((size_t)fd.name_off + fd.name_len <= ssz)
                            inp_names.emplace(sp + fd.name_off, fd.name_len);
                    }
                    for (uint32_t ai = 0; ai < sl.alias_cnt; ai++) {
                        const auto& ad = st.mini_pack.aliases[sl.alias_off + ai];
                        std::string_view tgt = ((size_t)ad.tgt_off + ad.tgt_len <= ssz)
                                                   ? std::string_view(sp + ad.tgt_off, ad.tgt_len)
                                                   : std::string_view();
                        if (inp_names.count(tgt)) ws.inproc_aliases.push_back(ai);
                        else ws.gas_aliases.push_back(ai);
                    }
                }
            }
            if (need_inproc) {
                ws.inproc_obj.clear();
                if (!host_asm::assemble_mini_funcs_inproc(
                        st.mini_pack, sl, ws.inproc_fns, ws.inproc_aliases, ws.inproc_obj)) {
                    need_inproc = false;
                    need_gas = true;
                    ws.gas_fns.clear();
                    for (uint32_t fi = 0; fi < sl.func_cnt; fi++) ws.gas_fns.push_back(fi);
                    ws.gas_aliases.clear();
                    for (uint32_t ai = 0; ai < sl.alias_cnt; ai++) ws.gas_aliases.push_back(ai);
                }
            }
        }
    } else {
        for (uint32_t fi = 0; fi < sl.func_cnt; fi++) ws.gas_fns.push_back(fi);
        for (uint32_t ai = 0; ai < sl.alias_cnt; ai++) ws.gas_aliases.push_back(ai);
        need_gas = (!ws.gas_fns.empty() || sl.top_asm_len > 0);
        if (do_trace) stats.as_fns.fetch_add(ws.gas_fns.size(), std::memory_order_relaxed);
    }

    if (need_gas) {
        std::string gas = host_asm::serialize_mini_subset_to_gas(
            st.mini_pack, sl, ws.gas_fns, ws.gas_aliases, sl.top_asm_len > 0);
        ws.gas_obj.clear();
        if (!host_asm::assemble_gas_to_obj(gas, sl.tu_id, ws.gas_obj)) return false;
    }

    ws.merged_obj.clear();
    const uint8_t* cur_a = base_elf + st.tu_off[sl.tu_id];
    size_t cur_a_sz = st.tu_size[sl.tu_id];
    bool merged_ok = false;
    if (need_inproc && need_gas) {
        ws.tmp_obj.clear();
        merged_ok = host_elf::merge_elf64_objs(cur_a, cur_a_sz, ws.inproc_obj.data(), ws.inproc_obj.size(), ws.tmp_obj) &&
                    host_elf::merge_elf64_objs(ws.tmp_obj.data(), ws.tmp_obj.size(), ws.gas_obj.data(), ws.gas_obj.size(), ws.merged_obj);
    } else if (need_inproc) {
        merged_ok = host_elf::merge_elf64_objs(cur_a, cur_a_sz, ws.inproc_obj.data(), ws.inproc_obj.size(), ws.merged_obj);
    } else {
        merged_ok = host_elf::merge_elf64_objs(cur_a, cur_a_sz, ws.gas_obj.data(), ws.gas_obj.size(), ws.merged_obj);
    }
    if (!merged_ok) {
        fprintf(stderr, "gpucc: ELF64 hybrid merge failed on tu=%u\n", sl.tu_id);
        return false;
    }
    ws.gas_obj.clear();

    if (do_trace) {
        uint64_t us = (uint64_t)std::chrono::duration_cast<std::chrono::microseconds>(
                          std::chrono::high_resolution_clock::now() - tj0).count();
        auto& tgt = need_gas ? stats.max_as_us : stats.max_inp_us;
        uint64_t prev = tgt.load(std::memory_order_relaxed);
        while (us > prev && !tgt.compare_exchange_weak(prev, us, std::memory_order_relaxed)) {}
    }
    return true;
}

bool run_wave_finalize(const WaveFinalizeState& st, const OutputSink& sink, bool append_archive) {
    const uint8_t* base_elf = st.pinned_ptr ? st.pinned_ptr : st.owned_elf_buf.data();
    const bool to_archive = !sink.archive_path.empty();
    const bool allow_inproc = (getenv("GPUCC_NO_INPROC_ASM") == nullptr);
    const bool do_trace = (getenv("GPUCC_TRACE") != nullptr);

    std::vector<std::vector<uint8_t>> arch_owned;
    std::vector<const uint8_t*> arch_ptrs;
    std::vector<size_t> arch_sizes;
    if (to_archive) {
        arch_owned.resize(st.num_tus);
        arch_ptrs.resize(st.num_tus, nullptr);
        arch_sizes.resize(st.num_tus, 0);
    }

    auto emit_tu_bytes = [&](uint32_t t, const uint8_t* data, size_t sz, std::vector<uint8_t>* owned_move = nullptr) -> bool {
        if (to_archive) {
            if (owned_move) {
                arch_owned[t] = std::move(*owned_move);
                arch_ptrs[t] = arch_owned[t].data();
                arch_sizes[t] = arch_owned[t].size();
            } else {
                arch_ptrs[t] = data;
                arch_sizes[t] = sz;
            }
            return true;
        }
        return write_tu_file(sink, t, data, sz);
    };

    auto tg_t0 = std::chrono::high_resolution_clock::now();
    size_t n_mini = st.mini_pack.tus.size();
    size_t n_full = st.full_inputs.size();
    std::vector<size_t> mini_order(n_mini);
    for (size_t i = 0; i < n_mini; i++) mini_order[i] = i;
    std::sort(mini_order.begin(), mini_order.end(), [&](size_t a, size_t b) {
        const auto& sa = st.mini_pack.tus[a];
        const auto& sb = st.mini_pack.tus[b];
        uint64_t wa = (sa.top_asm_len > 0 ? 1000000ULL + (uint64_t)sa.top_asm_len : 0ULL) + (uint64_t)sa.func_cnt * 16ULL;
        uint64_t wb = (sb.top_asm_len > 0 ? 1000000ULL + (uint64_t)sb.top_asm_len : 0ULL) + (uint64_t)sb.func_cnt * 16ULL;
        return wa > wb;
    });

    std::vector<uint32_t> pure_tus;
    pure_tus.reserve(st.num_tus);
    for (uint32_t t = 0; t < st.num_tus; t++) {
        if (st.tu_mode[t] == 0) pure_tus.push_back(t);
    }
    size_t n_pure = pure_tus.size();
    size_t total_jobs = n_full + n_mini + n_pure;
    auto tg_t1 = std::chrono::high_resolution_clock::now();

    std::atomic<bool> ok{true};
    HybridStats stats;
    if (total_jobs > 0) {
        std::atomic<size_t> next_idx{0};
        unsigned nthr = std::thread::hardware_concurrency();
        if (nthr < 4) nthr = 4;
        unsigned max_thr = to_archive ? 28u : 20u;
        if (nthr > max_thr) nthr = max_thr;
        if (nthr > total_jobs) nthr = (unsigned)total_jobs;
        std::vector<std::thread> workers;
        workers.reserve(nthr);
        for (unsigned th = 0; th < nthr; th++) {
            workers.emplace_back([&]() {
                WorkerScratch ws;
                while (true) {
                    size_t idx = next_idx.fetch_add(1);
                    if (idx >= total_jobs) break;
                    if (idx < n_full) {
                        const auto& fi = st.full_inputs[idx];
                        const char* fake_src_base = fi.src_slice.data() - fi.pp_off;
                        std::string gas = host_asm::serialize_tu_to_gas(fi, fake_src_base);
                        ws.gas_obj.clear();
                        if (!host_asm::assemble_gas_to_obj(gas, fi.tu_id, ws.gas_obj)) { ok = false; continue; }
                        if (!emit_tu_bytes(fi.tu_id, ws.gas_obj.data(), ws.gas_obj.size(), &ws.gas_obj)) ok = false;
                    } else if (idx < n_full + n_mini) {
                        const auto& sl = st.mini_pack.tus[mini_order[idx - n_full]];
                        if (!finalize_one_mini_tu(st, sl, base_elf, allow_inproc, do_trace, stats, ws)) {
                            ok = false; continue;
                        }
                        if (!emit_tu_bytes(sl.tu_id, ws.merged_obj.data(), ws.merged_obj.size(), &ws.merged_obj)) ok = false;
                    } else {
                        uint32_t t = pure_tus[idx - n_full - n_mini];
                        if (!emit_tu_bytes(t, base_elf + st.tu_off[t], st.tu_size[t])) ok = false;
                    }
                }
            });
        }
        for (auto& w : workers) w.join();
    }
    if (!ok.load()) return false;

    auto tg_t2 = std::chrono::high_resolution_clock::now();
    bool ret = true;
    if (to_archive) {
        ret = write_gnu_ar_archive(sink.archive_path, sink.rel_names, arch_ptrs, arch_sizes, append_archive);
    }
    if (do_trace) {
        auto tg_t3 = std::chrono::high_resolution_clock::now();
        double cls_ms = std::chrono::duration<double, std::milli>(tg_t1 - tg_t0).count();
        double wrk_ms = std::chrono::duration<double, std::milli>(tg_t2 - tg_t1).count();
        double ar_ms  = std::chrono::duration<double, std::milli>(tg_t3 - tg_t2).count();
        fprintf(stderr, "[TRACE-GAS] wave tus=%u pure=%zu mini=%zu(zero_as=%zu, hybrid=%zu, as_funcs=%zu/%zu) full=%zu\n",
                st.num_tus, n_pure, n_mini, stats.zero_as.load(), stats.hybrid.load(),
                stats.as_fns.load(), stats.tot_fns.load(), n_full);
        fprintf(stderr, "[TRACE-GAS-TIME] cls=%.2fms workers=%.2fms(max_as=%.2fms, max_inp=%.2fms) ar=%.2fms\n",
                cls_ms, wrk_ms, stats.max_as_us.load() / 1000.0, stats.max_inp_us.load() / 1000.0, ar_ms);
        fflush(stderr);
    }
    return ret;
}

} // namespace

void attach_hybrid_finalizer(
    CompiledObjResult& out,
    uint32_t num_tus,
    bool used_pinned,
    host_asm::MiniGasWavePack&& mini_pack,
    std::vector<host_asm::TuAsmInput>&& full_asm_inputs,
    std::shared_ptr<std::vector<char>> lazy_pch_src)
{
    auto st = std::make_shared<WaveFinalizeState>();
    st->num_tus = num_tus;
    if (used_pinned) st->pinned_ptr = out.pinned_buf;
    else st->owned_elf_buf = std::move(out.elf_buf);
    st->tu_off  = out.tu_off;
    st->tu_size = out.tu_size;
    st->tu_mode.assign(num_tus, 0);
    for (const auto& sl : mini_pack.tus) st->tu_mode[sl.tu_id] = 1;
    for (const auto& fi : full_asm_inputs) st->tu_mode[fi.tu_id] = 2;
    st->mini_pack    = std::move(mini_pack);
    st->full_inputs  = std::move(full_asm_inputs);
    st->lazy_pch_src = std::move(lazy_pch_src);

    out.async_finalize_and_write = [st](const OutputSink& sink, bool append_archive) -> bool {
        return run_wave_finalize(*st, sink, append_archive);
    };
}

} // namespace arch_d
