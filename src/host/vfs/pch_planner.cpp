#include "host/vfs/vfs_builder.hpp"
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <unordered_map>

namespace {

struct PchCand {
    int32_t fid;
    uint64_t cbytes;
    uint64_t score;
    uint64_t bs_hash;
    double avg_pos;
    const uint64_t* bs;
};

struct PchPlannerCtx {
    const std::vector<VfsFileEntry>& files;
    const std::vector<std::vector<int32_t>>& file_direct_incs;
    uint32_t nf;
    uint32_t nt;
    uint32_t W;

    void compute_closure(const std::vector<int32_t>& roots, uint64_t* out_bs) const {
        memset(out_bs, 0, sizeof(uint64_t) * W);
        std::vector<int32_t> stk = roots;
        while (!stk.empty()) {
            int32_t u = stk.back(); stk.pop_back();
            if (u < 0 || (uint32_t)u >= nf) continue;
            uint64_t mask = 1ULL << ((uint32_t)u & 63u);
            if (out_bs[(uint32_t)u >> 6] & mask) continue;
            out_bs[(uint32_t)u >> 6] |= mask;
            for (int32_t v : file_direct_incs[u]) {
                if (v >= 0 && (uint32_t)v < nf &&
                    !(out_bs[(uint32_t)v >> 6] & (1ULL << ((uint32_t)v & 63u))))
                    stk.push_back(v);
            }
        }
    }

    uint64_t bitset_bytes(const uint64_t* bs) const {
        uint64_t cb = 0;
        for (uint32_t w = 0; w < W; w++) {
            uint64_t bits = bs[w];
            while (bits) {
                uint32_t b = (uint32_t)__builtin_ctzll(bits);
                uint32_t fid = (w << 6) + b;
                if (fid < nf) cb += files[fid].data_len;
                bits &= bits - 1;
            }
        }
        return cb;
    }

    uint64_t delta_bytes(const uint64_t* add_bs, const uint64_t* cur_bs) const {
        uint64_t cb = 0;
        for (uint32_t w = 0; w < W; w++) {
            uint64_t bits = add_bs[w] & ~cur_bs[w];
            while (bits) {
                uint32_t b = (uint32_t)__builtin_ctzll(bits);
                uint32_t fid = (w << 6) + b;
                if (fid < nf) cb += files[fid].data_len;
                bits &= bits - 1;
            }
        }
        return cb;
    }

    bool is_subset(const uint64_t* sub, const uint64_t* sup) const {
        for (uint32_t w = 0; w < W; w++) {
            if (sub[w] & ~sup[w]) return false;
        }
        return true;
    }
};

std::vector<PchCand> select_pch_candidates(
    const PchPlannerCtx& ctx,
    const std::vector<uint32_t>& direct_freq,
    const std::vector<uint64_t>& direct_pos_sum,
    const std::vector<int32_t>& uniq_hdr_slot,
    const std::vector<uint64_t>& forced_bs,
    const std::vector<uint64_t>& hdr_closures,
    const std::vector<uint64_t>& tu_pre_bs,
    bool has_force_fids)
{
    const uint32_t min_df = (ctx.nt >= 256) ? 4u : 3u;
    const uint64_t min_cb = has_force_fids ? 65536ULL : 24576ULL;
    std::vector<PchCand> raw_cands;
    raw_cands.reserve(512);
    for (uint32_t h = 0; h < ctx.nf; h++) {
        if (direct_freq[h] < min_df) continue;
        if (forced_bs[h >> 6] & (1ULL << (h & 63u))) continue;
        if (ctx.files[h].guard_hash == 0) continue;
        int32_t sl = uniq_hdr_slot[h];
        if (sl < 0) continue;
        const uint64_t* bs = hdr_closures.data() + (size_t)sl * ctx.W;
        uint64_t cb = ctx.bitset_bytes(bs);
        if (cb < min_cb) continue;
        uint32_t hw = h >> 6;
        uint64_t hm = 1ULL << (h & 63u);
        uint32_t freq = 0;
        for (uint32_t t = 0; t < ctx.nt; t++) {
            if (tu_pre_bs[(size_t)t * ctx.W + hw] & hm) freq++;
        }
        if (freq < min_df) continue;
        uint64_t bsh = 14695981039346656037ULL;
        for (uint32_t w = 0; w < ctx.W; w++) { bsh ^= bs[w]; bsh *= 1099511628211ULL; }
        double apos = (double)direct_pos_sum[h] / (double)direct_freq[h];
        raw_cands.push_back({(int32_t)h, cb, (uint64_t)freq * cb, bsh, apos, bs});
    }
    std::sort(raw_cands.begin(), raw_cands.end(), [&](const PchCand& a, const PchCand& b) {
        if (a.score != b.score) return a.score > b.score;
        return direct_freq[a.fid] > direct_freq[b.fid];
    });

    // Deduplicate exact-identical closures (keep highest-direct_freq representative)
    std::vector<PchCand> cands;
    cands.reserve(raw_cands.size());
    std::unordered_map<uint64_t, std::vector<size_t>> bs_buckets;
    bs_buckets.reserve(raw_cands.size() * 2 + 16);
    for (const auto& rc : raw_cands) {
        bool dup = false;
        auto it = bs_buckets.find(rc.bs_hash);
        if (it != bs_buckets.end()) {
            for (size_t prev : it->second) {
                if (cands[prev].cbytes == rc.cbytes &&
                    memcmp(cands[prev].bs, rc.bs, sizeof(uint64_t) * ctx.W) == 0) {
                    dup = true;
                    break;
                }
            }
        }
        if (!dup) {
            bs_buckets[rc.bs_hash].push_back(cands.size());
            cands.push_back(rc);
            if (cands.size() >= 512) break;
        }
    }
    return cands;
}

void evaluate_pch_extensions(
    const PchPlannerCtx& ctx,
    const std::vector<PchCand>& cands,
    const std::vector<uint64_t>& tu_pre_bs,
    const std::vector<uint64_t>& tu_saved,
    const MultiPchPlan& plan,
    const std::vector<std::vector<uint64_t>>& pch_bs_list,
    const std::vector<uint64_t>& pch_bytes_list,
    int& best_ci,
    int& best_base_p,
    uint64_t& best_gain)
{
    const uint32_t np = (uint32_t)pch_bs_list.size();
    std::vector<std::vector<uint32_t>> owners(np);
    for (uint32_t t = 0; t < ctx.nt; t++) {
        int8_t pid = plan.tu_pch_id[t];
        if (pid >= 0 && (uint32_t)pid < np) owners[(uint32_t)pid].push_back(t);
    }

    struct ExtTask { uint32_t p; size_t ci; };
    std::vector<ExtTask> tasks;
    tasks.reserve(np * 32);
    for (uint32_t p = 0; p < np; p++) {
        if (owners[p].size() < 12 || plan.anchor_groups[p].size() >= 6) continue;
        if (pch_bytes_list[p] >= (9ULL * 1024 * 1024)) continue;
        const uint64_t* pbs = pch_bs_list[p].data();
        std::vector<std::pair<uint32_t, size_t>> top_c;
        top_c.reserve(64);
        for (size_t ci = 0; ci < cands.size(); ci++) {
            int32_t hf = cands[ci].fid;
            uint32_t aw = (uint32_t)hf >> 6;
            uint64_t am = 1ULL << ((uint32_t)hf & 63u);
            if (pbs[aw] & am) continue;
            uint32_t cnt = 0;
            for (uint32_t t : owners[p]) {
                if (tu_pre_bs[(size_t)t * ctx.W + aw] & am) cnt++;
            }
            if (cnt >= 8u) top_c.push_back({cnt, ci});
        }
        if (top_c.size() > 24) {
            std::partial_sort(top_c.begin(), top_c.begin() + 24, top_c.end(),
                              [](const auto& a, const auto& b) { return a.first > b.first; });
            top_c.resize(24);
        }
        for (const auto& tc : top_c) tasks.push_back({p, tc.second});
    }
    if (tasks.empty()) return;

    std::vector<uint64_t> task_gains(tasks.size(), 0);
    global_vfs_pool().parallel_for(tasks.size(), [&](size_t ti) {
        uint32_t p = tasks[ti].p;
        size_t ci  = tasks[ti].ci;
        const uint64_t* pbs = pch_bs_list[p].data();
        uint64_t add_b = ctx.delta_bytes(cands[ci].bs, pbs);
        if (add_b < 65536ULL) return;
        uint64_t ub = pch_bytes_list[p] + add_b;
        if (ub > (10ULL * 1024 * 1024)) return;
        uint32_t aw = (uint32_t)cands[ci].fid >> 6;
        uint64_t am = 1ULL << ((uint32_t)cands[ci].fid & 63u);
        const uint64_t* cbs = cands[ci].bs;
        uint64_t g = 0;
        uint32_t cnt = 0;
        for (uint32_t t : owners[p]) {
            if (ub <= tu_saved[t]) continue;
            const uint64_t* tbs = tu_pre_bs.data() + (size_t)t * ctx.W;
            if (!(tbs[aw] & am)) continue;
            if (ctx.is_subset(cbs, tbs)) {
                g += (ub - tu_saved[t]);
                cnt++;
            }
        }
        if (cnt >= 8u) task_gains[ti] = g;
    }, 8);

    for (size_t ti = 0; ti < tasks.size(); ti++) {
        if (task_gains[ti] > best_gain) {
            best_gain   = task_gains[ti];
            best_base_p = (int)tasks[ti].p;
            best_ci     = (int)tasks[ti].ci;
        }
    }
}

void augment_composite_pch(
    const PchPlannerCtx& ctx,
    const std::vector<PchCand>& cands,
    const std::vector<uint64_t>& tu_pre_bs,
    const std::vector<uint64_t>& tu_saved,
    std::vector<uint64_t>& cand_gains,
    std::vector<int32_t>& comp_fids,
    std::vector<uint64_t>& comp_bs,
    uint64_t& comp_bytes,
    uint64_t& comp_gain,
    std::vector<uint32_t>& match_tus)
{
    while (comp_fids.size() < 6 && comp_bytes < (9ULL * 1024 * 1024)) {
        global_vfs_pool().parallel_for(cands.size(), [&](size_t ci) {
            int32_t hf = cands[ci].fid;
            uint32_t aw = (uint32_t)hf >> 6;
            uint64_t am = 1ULL << ((uint32_t)hf & 63u);
            if (comp_bs[aw] & am) { cand_gains[ci] = 0; return; }
            uint64_t add_b = ctx.delta_bytes(cands[ci].bs, comp_bs.data());
            if (add_b < 65536ULL) { cand_gains[ci] = 0; return; }
            uint64_t ub = comp_bytes + add_b;
            if (ub > (10ULL * 1024 * 1024)) { cand_gains[ci] = 0; return; }
            uint64_t ug = 0;
            uint32_t ucnt = 0;
            const uint64_t* cbs = cands[ci].bs;
            for (uint32_t t : match_tus) {
                if (ub <= tu_saved[t]) continue;
                const uint64_t* tbs = tu_pre_bs.data() + (size_t)t * ctx.W;
                if (!(tbs[aw] & am)) continue;
                if (ctx.is_subset(cbs, tbs)) {
                    ug += (ub - tu_saved[t]);
                    ucnt++;
                }
            }
            cand_gains[ci] = (ucnt >= 6u) ? ug : 0ULL;
        }, 8);

        int aug_ci = -1;
        uint64_t aug_gain = comp_gain;
        for (size_t ci = 0; ci < cands.size(); ci++) {
            if (cand_gains[ci] > aug_gain) {
                aug_gain = cand_gains[ci];
                aug_ci = (int)ci;
            }
        }
        if (aug_ci < 0 || aug_gain < comp_gain + (comp_gain >> 6) + 524288ULL) break;

        int32_t hf = cands[aug_ci].fid;
        uint64_t add_b = ctx.delta_bytes(cands[aug_ci].bs, comp_bs.data());
        for (uint32_t w = 0; w < ctx.W; w++) comp_bs[w] |= cands[aug_ci].bs[w];
        comp_bytes += add_b;
        comp_gain = aug_gain;
        comp_fids.push_back(hf);

        std::vector<uint32_t> next_tus;
        next_tus.reserve(match_tus.size());
        uint32_t aw = (uint32_t)hf >> 6;
        uint64_t am = 1ULL << ((uint32_t)hf & 63u);
        const uint64_t* cbs = cands[aug_ci].bs;
        for (uint32_t t : match_tus) {
            const uint64_t* tbs = tu_pre_bs.data() + (size_t)t * ctx.W;
            if ((tbs[aw] & am) && ctx.is_subset(cbs, tbs)) next_tus.push_back(t);
        }
        match_tus.swap(next_tus);
        if (match_tus.size() < 8) break;
    }
}

} // namespace

// Ultra-Fast Parallel Memoized Strict-Subset Subsystem-Aware Composite Multi-PCH Discovery (<3ms)
void HostVfsBuilder::plan_multi_pch(
    const std::vector<int32_t>& tu_fids,
    const std::vector<int32_t>& force_fids,
    uint32_t max_pchs,
    MultiPchPlan& plan)
{
    plan.anchor_fids.clear();
    plan.anchor_groups.clear();
    plan.synth_fids.clear();
    plan.tu_pch_id.assign(tu_fids.size(), -1);
    if (max_pchs == 0 || tu_fids.size() < 16 || files.empty()) return;

    const uint32_t nf = (uint32_t)files.size();
    const uint32_t nt = (uint32_t)tu_fids.size();
    const uint32_t W = (nf + 63u) / 64u;
    PchPlannerCtx ctx{files, file_direct_incs, nf, nt, W};

    std::vector<uint64_t> forced_bs(W, 0);
    ctx.compute_closure(force_fids, forced_bs.data());

    std::vector<uint32_t> direct_freq(nf, 0);
    std::vector<uint64_t> direct_pos_sum(nf, 0);
    std::vector<int32_t> uniq_hdr_slot(nf, -1);
    std::vector<int32_t> uniq_hdrs;
    uniq_hdrs.reserve(1024);
    for (uint32_t t = 0; t < nt; t++) {
        int32_t tfid = tu_fids[t];
        const auto& pin = file_pre_def_incs[tfid];
        for (size_t pos = 0; pos < pin.size(); pos++) {
            int32_t h = pin[pos];
            if (h >= 0 && (uint32_t)h < nf) {
                direct_pos_sum[h] += (uint64_t)pos;
                if (direct_freq[h]++ == 0) {
                    uniq_hdr_slot[h] = (int32_t)uniq_hdrs.size();
                    uniq_hdrs.push_back(h);
                }
            }
        }
    }

    const size_t nh = uniq_hdrs.size();
    std::vector<uint64_t> hdr_closures(nh * W, 0);
    global_vfs_pool().parallel_for(nh, [&](size_t idx) {
        int32_t h = uniq_hdrs[idx];
        uint64_t* bs = hdr_closures.data() + idx * W;
        ctx.compute_closure({h}, bs);
        for (uint32_t w = 0; w < W; w++) bs[w] &= ~forced_bs[w];
    }, 8);

    std::vector<uint64_t> tu_pre_bs((size_t)nt * W, 0);
    global_vfs_pool().parallel_for(nt, [&](size_t t) {
        int32_t tfid = tu_fids[t];
        uint64_t* dst = tu_pre_bs.data() + t * W;
        for (int32_t h : file_pre_def_incs[tfid]) {
            if (h >= 0 && (uint32_t)h < nf) {
                int32_t sl = uniq_hdr_slot[h];
                if (sl >= 0) {
                    const uint64_t* src = hdr_closures.data() + (size_t)sl * W;
                    for (uint32_t w = 0; w < W; w++) dst[w] |= src[w];
                }
            }
        }
    }, 64);

    std::vector<PchCand> cands = select_pch_candidates(
        ctx, direct_freq, direct_pos_sum, uniq_hdr_slot, forced_bs, hdr_closures, tu_pre_bs, !force_fids.empty());

    const bool allow_composite = (getenv("GPUCC_NO_COMP_PCH") == nullptr);
    const uint64_t min_pch_gain = (nt >= 256) ? (2ULL * 1024 * 1024) : (1ULL * 1024 * 1024);

    std::vector<uint64_t> tu_saved(nt, 0);
    std::vector<bool> used_seed(cands.size(), false);
    std::vector<uint64_t> cand_gains(cands.size(), 0);
    std::vector<uint64_t> comp_bs(W, 0);

    std::vector<std::vector<uint64_t>> pch_bs_list;
    std::vector<uint64_t>              pch_bytes_list;
    pch_bs_list.reserve(max_pchs);
    pch_bytes_list.reserve(max_pchs);

    for (uint32_t k = 0; k < max_pchs; k++) {
        // 1. Evaluate all single-header seeds in parallel
        global_vfs_pool().parallel_for(cands.size(), [&](size_t ci) {
            if (used_seed[ci]) { cand_gains[ci] = 0; return; }
            uint64_t gain = 0;
            uint64_t cb = cands[ci].cbytes;
            const uint64_t* cbs = cands[ci].bs;
            uint32_t aw = (uint32_t)cands[ci].fid >> 6;
            uint64_t am = 1ULL << ((uint32_t)cands[ci].fid & 63u);
            for (uint32_t t = 0; t < nt; t++) {
                if (cb <= tu_saved[t]) continue;
                const uint64_t* tbs = tu_pre_bs.data() + (size_t)t * W;
                if (!(tbs[aw] & am)) continue;
                if (ctx.is_subset(cbs, tbs)) gain += (cb - tu_saved[t]);
            }
            cand_gains[ci] = gain;
        }, 8);

        int best_ci = -1;
        int best_base_p = -1;
        uint64_t best_gain = 0;
        for (size_t ci = 0; ci < cands.size(); ci++) {
            if (!used_seed[ci] && cand_gains[ci] > best_gain) {
                best_gain = cand_gains[ci];
                best_ci = (int)ci;
            }
        }

        // 2. Hierarchical Existing-PCH Extension
        if (allow_composite && !pch_bs_list.empty()) {
            evaluate_pch_extensions(ctx, cands, tu_pre_bs, tu_saved, plan, pch_bs_list, pch_bytes_list,
                                    best_ci, best_base_p, best_gain);
        }

        if (best_ci < 0 || best_gain < min_pch_gain) break;

        // 3. Initialize composite PCH k
        std::vector<int32_t> comp_fids;
        uint64_t comp_bytes = 0;
        if (best_base_p >= 0) {
            comp_fids = plan.anchor_groups[(size_t)best_base_p];
            comp_fids.push_back(cands[best_ci].fid);
            memcpy(comp_bs.data(), pch_bs_list[(size_t)best_base_p].data(), sizeof(uint64_t) * W);
            uint64_t add_b = ctx.delta_bytes(cands[best_ci].bs, comp_bs.data());
            for (uint32_t w = 0; w < W; w++) comp_bs[w] |= cands[best_ci].bs[w];
            comp_bytes = pch_bytes_list[(size_t)best_base_p] + add_b;
        } else {
            comp_fids.push_back(cands[best_ci].fid);
            memcpy(comp_bs.data(), cands[best_ci].bs, sizeof(uint64_t) * W);
            comp_bytes = cands[best_ci].cbytes;
        }

        std::vector<uint32_t> match_tus;
        match_tus.reserve(nt);
        for (uint32_t t = 0; t < nt; t++) {
            if (comp_bytes <= tu_saved[t]) continue;
            const uint64_t* tbs = tu_pre_bs.data() + (size_t)t * W;
            bool ok = true;
            for (int32_t hf : comp_fids) {
                if (!(tbs[(uint32_t)hf >> 6] & (1ULL << ((uint32_t)hf & 63u)))) { ok = false; break; }
            }
            if (ok && ctx.is_subset(comp_bs.data(), tbs)) match_tus.push_back(t);
        }
        uint64_t comp_gain = 0;
        for (uint32_t t : match_tus) comp_gain += (comp_bytes - tu_saved[t]);

        // 4. Greedily augment with additional pure-guarded headers
        if (allow_composite && match_tus.size() >= 8) {
            augment_composite_pch(ctx, cands, tu_pre_bs, tu_saved, cand_gains,
                                  comp_fids, comp_bs, comp_bytes, comp_gain, match_tus);
        }

        if (best_base_p < 0 && comp_fids.size() == 1) used_seed[best_ci] = true;

        if (comp_fids.size() > 1) {
            std::sort(comp_fids.begin(), comp_fids.end(), [&](int32_t a, int32_t b) {
                double pa = direct_freq[a] ? ((double)direct_pos_sum[a] / (double)direct_freq[a]) : 1e9;
                double pb = direct_freq[b] ? ((double)direct_pos_sum[b] / (double)direct_freq[b]) : 1e9;
                return pa < pb;
            });
        }

        int8_t pid = (int8_t)plan.anchor_fids.size();
        plan.anchor_fids.push_back(comp_fids[0]);
        plan.anchor_groups.push_back(comp_fids);
        pch_bs_list.push_back(comp_bs);
        pch_bytes_list.push_back(comp_bytes);

        uint32_t cnt = 0;
        for (uint32_t t : match_tus) {
            if (comp_bytes <= tu_saved[t]) continue;
            tu_saved[t] = comp_bytes;
            plan.tu_pch_id[t] = pid;
            cnt++;
        }
        std::string vpath = "/__gpucc_pch_" + std::to_string((int)pid) + ".c";
        std::string vsrc;
        std::string trace_names;
        for (size_t hi = 0; hi < comp_fids.size(); hi++) {
            int32_t hf = comp_fids[hi];
            std::string apath(paths_buf.c_str() + files[hf].path_off, files[hf].path_len);
            vsrc += "#include \"" + apath + "\"\n";
            if (getenv("GPUCC_TRACE")) {
                if (hi > 0) trace_names += " + ";
                size_t sl = apath.rfind("/include/");
                trace_names += (sl != std::string::npos) ? apath.substr(sl + 9) : apath;
            }
        }
        int32_t sfid = add_virtual_file(vpath, vsrc);
        plan.synth_fids.push_back(sfid);
        if (getenv("GPUCC_TRACE")) {
            fprintf(stderr, "[TRACE-PCH] PCH %2d: [%s] (%.0fKB -> +%.1fMB, %u TUs)\n",
                    (int)pid, trace_names.c_str(), comp_bytes / 1024.0, comp_gain / 1048576.0, cnt);
        }
    }
}
