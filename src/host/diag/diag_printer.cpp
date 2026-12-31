#include "host/diag/diag_printer.hpp"
#include "core/dev_utils.cuh"
#include "frontend/preprocess/preprocess.hpp"
#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace {

inline bool is_id_start(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '$';
}
inline bool is_id_cont(unsigned char c) {
    return is_id_start(c) || (c >= '0' && c <= '9');
}
inline bool is_sp(unsigned char c) {
    return c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\v' || c == '\f';
}

struct ResolvedDiag {
    uint32_t tu_id = 0;
    uint8_t  stage = 0;
    uint8_t  severity = DIAG_ERROR;
    uint32_t line = 1;
    uint32_t col = 1;
    uint32_t tok_len = 1;
    std::string file;
    std::string msg;
    std::string raw_line;
    bool has_raw_line = false;
};

int32_t find_vfs_file_for_offset(const std::vector<VfsFileEntry>& files, uint32_t off) {
    if (files.empty()) return -1;
    size_t l = 0, r = files.size();
    while (l < r) {
        size_t m = (l + r) >> 1;
        if (files[m].data_off + files[m].data_len <= off) l = m + 1;
        else r = m;
    }
    if (l < files.size() && off >= files[l].data_off && off <= files[l].data_off + files[l].data_len) {
        return (int32_t)l;
    }
    // Fallback linear scan in case files are not strictly contiguous
    for (size_t i = 0; i < files.size(); i++) {
        if (off >= files[i].data_off && off <= files[i].data_off + files[i].data_len) {
            return (int32_t)i;
        }
    }
    return -1;
}

std::string resolve_display_file(
    int32_t fid,
    const std::vector<VfsFileEntry>& files,
    const std::vector<char>& paths,
    const PpSourceMapSnapshot& smap)
{
    if (fid >= 0 && (size_t)fid < files.size()) {
        const VfsFileEntry& fe = files[(size_t)fid];
        if (fe.path_off <= paths.size() && fe.path_len <= paths.size() - fe.path_off) {
            return std::string(paths.data() + fe.path_off, fe.path_len);
        }
    } else if (fid <= -2) {
        uint32_t vid = (uint32_t)(-(fid + 2));
        if (vid < smap.vfiles.size()) {
            const PpVFileEntry& vf = smap.vfiles[vid];
            if (vf.off <= smap.vfile_text.size() && vf.len <= smap.vfile_text.size() - vf.off) {
                return std::string(smap.vfile_text.data() + vf.off, vf.len);
            }
        }
    }
    return "<input>";
}

// Extract raw line [line_s, line_e) containing vfs_pos inside fe, plus 1-based phys_line and phys_col.
void locate_in_vfs_file(
    const std::vector<char>& vfs_data,
    const VfsFileEntry& fe,
    uint32_t vfs_pos,
    uint32_t& out_phys_line,
    uint32_t& out_phys_col,
    uint32_t& out_line_s,
    uint32_t& out_line_e)
{
    uint32_t fstart = fe.data_off;
    uint32_t fend   = fe.data_off + fe.data_len;
    if (fend > vfs_data.size()) fend = (uint32_t)vfs_data.size();
    if (fstart > fend) fstart = fend;
    if (vfs_pos < fstart) vfs_pos = fstart;
    if (vfs_pos > fend)   vfs_pos = fend;

    uint32_t ls = vfs_pos;
    while (ls > fstart && vfs_data[ls - 1] != '\n') ls--;
    uint32_t le = vfs_pos;
    while (le < fend && vfs_data[le] != '\n' && vfs_data[le] != '\r') le++;

    uint32_t nl = 0;
    for (uint32_t p = fstart; p < ls; p++) {
        if (vfs_data[p] == '\n') nl++;
    }
    out_phys_line = 1u + nl;
    out_phys_col  = (vfs_pos - ls) + 1u;
    out_line_s    = ls;
    out_line_e    = le;
}

inline bool is_digit_sep_quote_host(const char* buf, uint32_t pos, uint32_t base) {
    if (pos <= base) return false;
    unsigned char p1 = (unsigned char)buf[pos - 1u];
    if (!is_id_cont(p1)) return false;
    if (p1 == 'L' || p1 == 'u' || p1 == 'U') {
        if (pos <= base + 1u || !is_id_cont((unsigned char)buf[pos - 2u])) return false;
    } else if (p1 == '8' && pos >= base + 2u && buf[pos - 2u] == 'u') {
        if (pos <= base + 2u || !is_id_cont((unsigned char)buf[pos - 3u])) return false;
    }
    return true;
}

// Extract the next C token starting at or after pos within [pos, end).
std::string extract_next_tok(const char* buf, uint32_t pos, uint32_t end, uint32_t& tok_s, uint32_t& tok_e) {
    while (pos < end) {
        unsigned char c = (unsigned char)buf[pos];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\v' || c == '\f') { pos++; continue; }
        if (c == '/' && pos + 1 < end && buf[pos + 1] == '/') return std::string();
        if (c == '/' && pos + 1 < end && buf[pos + 1] == '*') {
            pos += 2;
            while (pos + 1 < end && !(buf[pos] == '*' && buf[pos + 1] == '/')) pos++;
            if (pos + 1 < end) pos += 2;
            else return std::string();
            continue;
        }
        break;
    }
    if (pos >= end) return std::string();
    tok_s = pos;
    unsigned char c = (unsigned char)buf[pos];
    if ((c == 'L' || c == 'u' || c == 'U') && pos + 1 < end && (buf[pos + 1] == '"' || buf[pos + 1] == '\'')) {
        char q = buf[pos + 1];
        pos += 2;
        while (pos < end && buf[pos] != q) {
            if (buf[pos] == '\\' && pos + 1 < end) pos += 2;
            else pos++;
        }
        if (pos < end) pos++;
    } else if (c == 'u' && pos + 2 < end && buf[pos + 1] == '8' && (buf[pos + 2] == '"' || buf[pos + 2] == '\'')) {
        char q = buf[pos + 2];
        pos += 3;
        while (pos < end && buf[pos] != q) {
            if (buf[pos] == '\\' && pos + 1 < end) pos += 2;
            else pos++;
        }
        if (pos < end) pos++;
    } else if (is_id_start(c)) {
        pos++;
        while (pos < end && is_id_cont((unsigned char)buf[pos])) pos++;
    } else if (c >= '0' && c <= '9') {
        pos++;
        while (pos < end && (is_id_cont((unsigned char)buf[pos]) || buf[pos] == '.' || buf[pos] == '\'')) pos++;
    } else if (c == '"' || c == '\'') {
        char q = (char)c;
        pos++;
        while (pos < end && buf[pos] != q) {
            if (buf[pos] == '\\' && pos + 1 < end) pos += 2;
            else pos++;
        }
        if (pos < end) pos++;
    } else {
        // Multi-char operators
        pos++;
        if (pos < end) {
            char c2 = buf[pos];
            if ((c == '-' && (c2 == '>' || c2 == '-' || c2 == '=')) ||
                (c == '+' && (c2 == '+' || c2 == '=')) ||
                (c == '&' && (c2 == '&' || c2 == '=')) ||
                (c == '|' && (c2 == '|' || c2 == '=')) ||
                (c == '=' && c2 == '=') || (c == '!' && c2 == '=') ||
                (c == '*' && c2 == '=') || (c == '/' && c2 == '=') ||
                (c == '%' && c2 == '=') || (c == '^' && c2 == '=') ||
                (c == '#' && c2 == '#')) {
                pos++;
            } else if ((c == '<' || c == '>') && c2 == c) {
                pos++;
                if (pos < end && buf[pos] == '=') pos++;
            } else if ((c == '<' || c == '>') && c2 == '=') {
                pos++;
            } else if (c == '.' && c2 == '.' && pos + 1 < end && buf[pos + 1] == '.') {
                pos += 2;
            }
        }
    }
    tok_e = pos;
    return std::string(buf + tok_s, tok_e - tok_s);
}

// Check if token string `tok` matches at `buf[p .. p + tlen)` with lexical boundaries.
bool tok_matches_at(const char* buf, uint32_t line_s, uint32_t line_e, uint32_t p, const std::string& tok) {
    uint32_t tlen = (uint32_t)tok.size();
    if (tlen == 0 || p + tlen > line_e) return false;
    if (memcmp(buf + p, tok.data(), tlen) != 0) return false;
    unsigned char first = (unsigned char)tok[0];
    unsigned char last  = (unsigned char)tok[tlen - 1];
    if (is_id_cont(first) && p > line_s && is_id_cont((unsigned char)buf[p - 1])) return false;
    if (is_id_cont(last) && p + tlen < line_e && is_id_cont((unsigned char)buf[p + tlen])) return false;
    // Prevent matching single-char op inside a 2-char op like '==' or '!=' or '+=' or '->'
    if (tlen == 1) {
        char ch = tok[0];
        char prev = (p > line_s) ? buf[p - 1] : '\0';
        char next = (p + 1 < line_e) ? buf[p + 1] : '\0';
        if (ch == '=' && (prev == '=' || prev == '!' || prev == '<' || prev == '>' ||
                          prev == '+' || prev == '-' || prev == '*' || prev == '/' ||
                          prev == '%' || prev == '&' || prev == '|' || prev == '^' ||
                          next == '=')) return false;
        if (ch == '*' && (next == '=' || prev == '/' || next == '/')) return false;
        if (ch == '/' && (next == '=' || next == '/' || next == '*' || prev == '*')) return false;
        if (ch == '%' && next == '=') return false;
        if (ch == '+' && (prev == '+' || next == '+' || next == '=')) return false;
        if (ch == '-' && (prev == '-' || next == '-' || next == '=' || next == '>')) return false;
        if (ch == '&' && (prev == '&' || next == '&' || next == '=')) return false;
        if (ch == '|' && (prev == '|' || next == '|' || next == '=')) return false;
        if (ch == '<' && (prev == '<' || next == '<' || next == '=')) return false;
        if (ch == '>' && (prev == '>' || next == '>' || next == '=' || prev == '-')) return false;
    }
    return true;
}

// Snap column of an expanded/comment-stripped chunk token onto the raw physical source line.
uint32_t snap_col_on_raw_line(
    const char* raw_buf, uint32_t raw_s, uint32_t raw_e, uint32_t min_raw_pos,
    const char* pp_buf, uint32_t pp_line_s, uint32_t pp_line_e,
    uint32_t pp_off, uint32_t tok_len, uint32_t fallback_col)
{
    uint32_t raw_len = (raw_e > raw_s) ? (raw_e - raw_s) : 0u;
    if (raw_len == 0) return 1u;

    // Extract target token and immediate right-neighbor token on preprocessed line
    std::string tok;
    uint32_t eff_tok_len = tok_len;
    if (pp_off < pp_line_e) {
        if (eff_tok_len > 0 && pp_off + eff_tok_len <= pp_line_e) {
            tok.assign(pp_buf + pp_off, eff_tok_len);
        } else {
            uint32_t ts = 0, te = 0;
            tok = extract_next_tok(pp_buf, pp_off, pp_line_e, ts, te);
            eff_tok_len = (uint32_t)tok.size();
        }
    }
    if (tok.empty()) {
        return (fallback_col >= 1u && fallback_col <= raw_len + 1u) ? fallback_col : 1u;
    }

    uint32_t nt_s = 0, nt_e = 0;
    std::string next_tok = extract_next_tok(pp_buf, pp_off + eff_tok_len, pp_line_e, nt_s, nt_e);
    bool tok_is_quote = (tok[0] == '"' || tok[0] == '\'');

    // Count occurrences of `tok` before `pp_off` on the preprocessed line
    uint32_t occ_before = 0;
    for (uint32_t p = pp_line_s; p < pp_off; ) {
        char ch = pp_buf[p];
        if (!tok_is_quote && (ch == '"' || (ch == '\'' && !is_digit_sep_quote_host(pp_buf, p, pp_line_s)))) {
            char q = ch; p++;
            while (p < pp_off && pp_buf[p] != q) {
                if (pp_buf[p] == '\\' && p + 1 < pp_off) p += 2;
                else p++;
            }
            if (p < pp_off) p++;
            continue;
        }
        if (tok_matches_at(pp_buf, pp_line_s, pp_line_e, p, tok)) {
            occ_before++;
            p += (uint32_t)tok.size();
            continue;
        }
        p++;
    }

    struct Cand {
        uint32_t col;
        bool     next_matches;
    };
    std::vector<Cand> cands;
    uint32_t scan_s = (min_raw_pos > raw_s && min_raw_pos < raw_e) ? min_raw_pos : raw_s;
    for (uint32_t p = scan_s; p < raw_e; ) {
        char ch = raw_buf[p];
        if (ch == '/' && p + 1 < raw_e && raw_buf[p + 1] == '/') break;
        if (ch == '/' && p + 1 < raw_e && raw_buf[p + 1] == '*') {
            p += 2;
            while (p + 1 < raw_e && !(raw_buf[p] == '*' && raw_buf[p + 1] == '/')) p++;
            if (p + 1 < raw_e) p += 2;
            else break;
            continue;
        }
        if (!tok_is_quote && (ch == '"' || (ch == '\'' && !is_digit_sep_quote_host(raw_buf, p, raw_s)))) {
            char q = ch; p++;
            while (p < raw_e && raw_buf[p] != q) {
                if (raw_buf[p] == '\\' && p + 1 < raw_e) p += 2;
                else p++;
            }
            if (p < raw_e) p++;
            continue;
        }
        if (tok_matches_at(raw_buf, raw_s, raw_e, p, tok)) {
            bool nm = false;
            if (!next_tok.empty()) {
                uint32_t rns = 0, rne = 0;
                std::string rnt = extract_next_tok(raw_buf, p + (uint32_t)tok.size(), raw_e, rns, rne);
                nm = (rnt == next_tok);
            }
            cands.push_back({(p - raw_s) + 1u, nm});
            p += (uint32_t)tok.size();
            continue;
        }
        p++;
    }

    if (cands.size() == 1u) {
        return cands[0].col;
    }
    if (cands.size() > 1u) {
        if (occ_before < cands.size() && (next_tok.empty() || cands[occ_before].next_matches)) {
            return cands[occ_before].col;
        }
        // Prefer candidate whose right neighbor matches next_tok and is closest in index to occ_before
        int best_idx = -1;
        uint32_t best_dist = UINT32_MAX;
        for (size_t i = 0; i < cands.size(); i++) {
            if (!cands[i].next_matches) continue;
            uint32_t d = (i >= occ_before) ? ((uint32_t)i - occ_before) : (occ_before - (uint32_t)i);
            if (d < best_dist) { best_dist = d; best_idx = (int)i; }
        }
        if (best_idx >= 0) return cands[(size_t)best_idx].col;
        size_t idx = (occ_before < cands.size()) ? (size_t)occ_before : (cands.size() - 1u);
        return cands[idx].col;
    }

    // Token came from inside a macro body expansion (e.g. `return BAD_OP(a);`):
    // snap to first uppercase/macro call identifier on raw line if present, else fallback_col.
    for (uint32_t p = scan_s; p < raw_e; ) {
        char ch = raw_buf[p];
        if (ch == '/' && p + 1 < raw_e && raw_buf[p + 1] == '/') break;
        if (ch == '/' && p + 1 < raw_e && raw_buf[p + 1] == '*') {
            p += 2;
            while (p + 1 < raw_e && !(raw_buf[p] == '*' && raw_buf[p + 1] == '/')) p++;
            if (p + 1 < raw_e) p += 2;
            else break;
            continue;
        }
        if (ch == '"' || (ch == '\'' && !is_digit_sep_quote_host(raw_buf, p, raw_s))) {
            char q = ch; p++;
            while (p < raw_e && raw_buf[p] != q) {
                if (raw_buf[p] == '\\' && p + 1 < raw_e) p += 2;
                else p++;
            }
            if (p < raw_e) p++;
            continue;
        }
        if (is_id_start((unsigned char)ch)) {
            uint32_t is = p;
            bool has_upper = false;
            while (p < raw_e && is_id_cont((unsigned char)raw_buf[p])) {
                if (raw_buf[p] >= 'A' && raw_buf[p] <= 'Z') has_upper = true;
                p++;
            }
            if (has_upper) return (is - raw_s) + 1u;
            continue;
        }
        p++;
    }
    return (fallback_col >= 1u && fallback_col <= raw_len + 1u) ? fallback_col : 1u;
}

// Compute physical newline offset inside a chunk when total_out_nl < total_raw_nl
// (caused by \\\n line splicing outside macro arguments).
uint32_t map_out_nl_to_phys_nl(
    const char* vfs_data, uint32_t src_off, uint32_t src_len,
    uint32_t target_out_nl, uint32_t& out_vfs_line_pos)
{
    uint32_t p = src_off;
    uint32_t end = src_off + src_len;
    uint32_t cur_out_nl = 0;
    uint32_t cur_phys_nl = 0;
    out_vfs_line_pos = src_off;
    while (p < end && cur_out_nl < target_out_nl) {
        char c = vfs_data[p];
        if (c == '\\') {
            if (p + 1 < end && vfs_data[p + 1] == '\n') {
                cur_phys_nl++;
                p += 2;
                continue;
            }
            if (p + 2 < end && vfs_data[p + 1] == '\r' && vfs_data[p + 2] == '\n') {
                cur_phys_nl++;
                p += 3;
                continue;
            }
        }
        if (c == '\n') {
            cur_phys_nl++;
            cur_out_nl++;
            p++;
            out_vfs_line_pos = p;
            continue;
        }
        p++;
    }
    return cur_phys_nl;
}

// Advance `n_nl` physical newlines forward from `start_off` within [start_off, fend).
uint32_t advance_phys_newlines(const char* vfs_data, uint32_t start_off, uint32_t fend, uint32_t n_nl) {
    uint32_t p = start_off;
    uint32_t seen = 0;
    while (p < fend && seen < n_nl) {
        if (vfs_data[p] == '\n') seen++;
        p++;
    }
    return p;
}

void print_caret_snippet(const ResolvedDiag& d) {
    if (!d.has_raw_line) return;
    char lbuf[32];
    int lwidth = snprintf(lbuf, sizeof(lbuf), "%u", d.line);
    if (lwidth < 4) lwidth = 4;
    fprintf(stderr, " %*u | %s\n", lwidth, d.line, d.raw_line.c_str());
    fprintf(stderr, " %*s | ", lwidth, "");
    uint32_t col0 = (d.col > 0) ? (d.col - 1u) : 0u;
    uint32_t limit = (uint32_t)d.raw_line.size();
    for (uint32_t i = 0; i < col0 && i < limit; i++) {
        fputc((d.raw_line[i] == '\t') ? '\t' : ' ', stderr);
    }
    for (uint32_t i = limit; i < col0; i++) fputc(' ', stderr);
    fputc('^', stderr);
    uint32_t tlen = (d.tok_len > 1u) ? d.tok_len : 1u;
    if (tlen > 32u) tlen = 32u;
    for (uint32_t i = 1u; i < tlen; i++) fputc('~', stderr);
    fputc('\n', stderr);
}

} // namespace

bool print_gpu_diagnostics(
    const GpuDiagArena& diag,
    uint32_t raw_cnt,
    const GpuVfs& vfs,
    const TokenStreamSoA& ts,
    const GpuPchContext* pch,
    uint32_t compile_flags,
    uint32_t num_tus,
    std::vector<uint8_t>& tu_failed)
{
    if (raw_cnt == 0 || !diag.d_recs || diag.cap == 0) return false;
    uint32_t cnt = (raw_cnt < diag.cap) ? raw_cnt : diag.cap;

    std::vector<GpuDiagRec> recs(cnt);
    CUDA_CHECK(cudaMemcpy(recs.data(), diag.d_recs, sizeof(GpuDiagRec) * cnt, cudaMemcpyDeviceToHost));

    // Fetch VFS metadata + raw source text (cold error path only)
    std::vector<VfsFileEntry> vfs_files(vfs.num_files);
    std::vector<char> vfs_paths(vfs.paths_size);
    std::vector<char> vfs_data(vfs.data_size);
    if (vfs.num_files > 0 && vfs.d_files) {
        CUDA_CHECK(cudaMemcpy(vfs_files.data(), vfs.d_files, sizeof(VfsFileEntry) * vfs.num_files, cudaMemcpyDeviceToHost));
    }
    if (vfs.paths_size > 0 && vfs.d_paths) {
        CUDA_CHECK(cudaMemcpy(vfs_paths.data(), vfs.d_paths, vfs.paths_size, cudaMemcpyDeviceToHost));
    }
    if (vfs.data_size > 0 && vfs.d_data) {
        CUDA_CHECK(cudaMemcpy(vfs_data.data(), vfs.d_data, vfs.data_size, cudaMemcpyDeviceToHost));
    }

    PpSourceMapSnapshot smap;
    bool have_smap = pp_fetch_source_map_snapshot(smap);

    bool need_ts_src = false;
    for (const auto& r : recs) {
        if (r.stage != DSTG_PP_RAW && (r.byte_off & 0x40000000u) == 0u) {
            need_ts_src = true;
            break;
        }
    }
    std::vector<char> h_ts_src;
    if (need_ts_src && ts.src_size > 0 && ts.d_src) {
        h_ts_src.resize(ts.src_size);
        CUDA_CHECK(cudaMemcpy(h_ts_src.data(), ts.d_src, ts.src_size, cudaMemcpyDeviceToHost));
    }

    const bool werror = (compile_flags & CF_WERROR) != 0;
    std::vector<ResolvedDiag> resolved;
    resolved.reserve(cnt);

    for (const auto& rec : recs) {
        if (rec.severity == DIAG_NONE) continue;
        ResolvedDiag rd;
        rd.tu_id    = rec.tu_id;
        rd.stage    = rec.stage;
        rd.severity = rec.severity;
        if (werror && rd.severity == DIAG_WARNING) rd.severity = DIAG_ERROR;
        rd.tok_len  = (rec.tok_len > 0u) ? rec.tok_len : 1u;
        // Guarantee NUL termination
        size_t mlen = strnlen(rec.msg, sizeof(rec.msg));
        rd.msg.assign(rec.msg, mlen);

        if (rec.stage == DSTG_PP_RAW) {
            rd.file = resolve_display_file(rec.raw_file_id, vfs_files, vfs_paths, smap);
            int32_t phys_fid = (rec.raw_file_id >= 0 && (size_t)rec.raw_file_id < vfs_files.size())
                                   ? rec.raw_file_id
                                   : find_vfs_file_for_offset(vfs_files, rec.byte_off);
            if (phys_fid >= 0) {
                uint32_t pline = 1, pcol = 1, ls = 0, le = 0;
                locate_in_vfs_file(vfs_data, vfs_files[(size_t)phys_fid], rec.byte_off, pline, pcol, ls, le);
                rd.line = (rec.line_override > 0u) ? rec.line_override : pline;
                rd.col  = (rec.col_override > 0u)  ? rec.col_override  : pcol;
                if (le >= ls && le <= vfs_data.size()) {
                    rd.raw_line.assign(vfs_data.data() + ls, le - ls);
                    rd.has_raw_line = true;
                }
            } else {
                rd.line = (rec.line_override > 0u) ? rec.line_override : 1u;
                rd.col  = (rec.col_override > 0u)  ? rec.col_override  : 1u;
            }
        } else if ((rec.byte_off & 0x40000000u) != 0u) {
            // Diagnostic originating from PCH token stream
            rd.file = "<pch>";
            uint32_t pp_off = rec.byte_off & 0x3FFFFFFFu;
            if (pch && !pch->h_pch_src.empty()) {
                uint32_t off = (pp_off < pch->h_pch_src.size()) ? pp_off : (uint32_t)pch->h_pch_src.size();
                uint32_t ls = off;
                while (ls > 0 && pch->h_pch_src[ls - 1] != '\n') ls--;
                uint32_t le = off;
                while (le < pch->h_pch_src.size() && pch->h_pch_src[le] != '\n' && pch->h_pch_src[le] != '\r') le++;
                uint32_t nl = 0;
                for (uint32_t p = 0; p < ls; p++) if (pch->h_pch_src[p] == '\n') nl++;
                rd.line = 1u + nl;
                rd.col  = (off - ls) + 1u;
                rd.raw_line.assign(pch->h_pch_src.data() + ls, le - ls);
                rd.has_raw_line = true;
            }
        } else if (have_smap && rec.tu_id < smap.num_tus && !smap.flat_chunks.empty()) {
            uint32_t pp_off = rec.byte_off & 0x3FFFFFFFu;
            uint32_t cs = smap.tu_coff[rec.tu_id];
            uint32_t ce = smap.tu_coff[rec.tu_id + 1u];
            if (ce > smap.total_chunks) ce = smap.total_chunks;
            uint32_t cid = cs;
            bool at_eof_clamp = false;
            if (cs < ce) {
                if (pp_off >= smap.cout_off[ce]) {
                    cid = ce - 1u;
                    at_eof_clamp = true;
                } else if (pp_off <= smap.cout_off[cs]) {
                    cid = cs;
                } else {
                    uint32_t lo = cs, hi = ce;
                    while (lo + 1u < hi) {
                        uint32_t mid = (lo + hi) >> 1;
                        if (smap.cout_off[mid] <= pp_off) lo = mid;
                        else hi = mid;
                    }
                    cid = lo;
                }
                // If we landed on CHK_TU_END / CHK_CONT_PREV / empty chunk, step back to last real chunk
                if ((smap.flat_chunks[cid].flags & (CHK_TU_END | CHK_CONT_PREV)) != 0u ||
                    smap.flat_chunks[cid].src_len == 0u) {
                    at_eof_clamp = true;
                    bool found_real = false;
                    for (uint32_t k = cid; k > cs; ) {
                        k--;
                        const PpChunk& pc = smap.flat_chunks[k];
                        if (!(pc.flags & (CHK_TU_END | CHK_TMPL_BLOB | CHK_CONT_PREV)) && pc.src_len > 0u) {
                            cid = k;
                            found_real = true;
                            break;
                        }
                    }
                    if (!found_real && cid < ce && (smap.flat_chunks[cid].flags & CHK_TU_END)) {
                        // Empty TU with only CHK_TU_END
                        rd.file = resolve_display_file(smap.flat_chunks[cid].file_id, vfs_files, vfs_paths, smap);
                        rd.line = 1u;
                        rd.col  = 1u;
                        resolved.push_back(std::move(rd));
                        continue;
                    }
                }

                const PpChunk& c = smap.flat_chunks[cid];
                rd.file = resolve_display_file(c.file_id, vfs_files, vfs_paths, smap);
                int32_t phys_fid = (c.file_id >= 0 && (size_t)c.file_id < vfs_files.size())
                                       ? c.file_id
                                       : find_vfs_file_for_offset(vfs_files, c.src_off);
                uint32_t c_out_s = smap.cout_off[cid];
                uint32_t c_out_l = smap.cout_len[cid];
                uint32_t rel = at_eof_clamp ? c_out_l : ((pp_off >= c_out_s) ? (pp_off - c_out_s) : 0u);

                if ((c.flags & CHK_RAW_COPY_SAFE) != 0u && phys_fid >= 0) {
                    uint32_t rclamp = (rel <= c.src_len) ? rel : c.src_len;
                    if (at_eof_clamp && rclamp > 0u &&
                        c.src_off + rclamp - 1u < vfs_data.size() &&
                        vfs_data[c.src_off + rclamp - 1u] == '\n') {
                        rclamp--;
                    }
                    uint32_t vfs_pos = c.src_off + rclamp;
                    uint32_t nl = 0;
                    uint32_t scan_e = (vfs_pos <= vfs_data.size()) ? vfs_pos : (uint32_t)vfs_data.size();
                    for (uint32_t p = c.src_off; p < scan_e; p++) {
                        if (vfs_data[p] == '\n') nl++;
                    }
                    rd.line = c.line_start + nl;
                    uint32_t pline = 1, pcol = 1, ls = 0, le = 0;
                    locate_in_vfs_file(vfs_data, vfs_files[(size_t)phys_fid], vfs_pos, pline, pcol, ls, le);
                    rd.col = pcol;
                    if (le >= ls && le <= vfs_data.size()) {
                        rd.raw_line.assign(vfs_data.data() + ls, le - ls);
                        rd.has_raw_line = true;
                    }
                } else if (phys_fid >= 0) {
                    const VfsFileEntry& fe = vfs_files[(size_t)phys_fid];
                    uint32_t fend = fe.data_off + fe.data_len;
                    if (fend > vfs_data.size()) fend = (uint32_t)vfs_data.size();

                    if (at_eof_clamp) {
                        uint32_t vfs_pos = c.src_off + c.src_len;
                        if (vfs_pos > fend) vfs_pos = fend;
                        if (vfs_pos > c.src_off && vfs_data[vfs_pos - 1u] == '\n') vfs_pos--;
                        uint32_t nl = 0;
                        for (uint32_t p = c.src_off; p < vfs_pos; p++) {
                            if (vfs_data[p] == '\n') nl++;
                        }
                        rd.line = c.line_start + nl;
                        uint32_t pline = 1, pcol = 1, ls = 0, le = 0;
                        locate_in_vfs_file(vfs_data, fe, vfs_pos, pline, pcol, ls, le);
                        rd.col = pcol;
                        if (le >= ls && le <= vfs_data.size()) {
                            rd.raw_line.assign(vfs_data.data() + ls, le - ls);
                            rd.has_raw_line = true;
                        }
                    } else {
                        uint32_t out_s = c_out_s;
                        uint32_t out_e = c_out_s + c_out_l;
                        if (out_e > h_ts_src.size()) out_e = (uint32_t)h_ts_src.size();
                        uint32_t clamped_pp = (pp_off < out_e) ? pp_off : out_e;

                        uint32_t nl_in_out = 0;
                        uint32_t pp_line_s = out_s;
                        for (uint32_t p = out_s; p < clamped_pp; p++) {
                            if (h_ts_src[p] == '\n') {
                                nl_in_out++;
                                pp_line_s = p + 1u;
                            }
                        }
                        uint32_t pp_line_e = clamped_pp;
                        while (pp_line_e < out_e && h_ts_src[pp_line_e] != '\n' && h_ts_src[pp_line_e] != '\r') {
                            pp_line_e++;
                        }

                        // Count total newlines in chunk's output (excluding trailing '\n' appended by expander)
                        // vs total physical newlines in chunk's raw VFS slice.
                        uint32_t body_out_e = (out_e > out_s && h_ts_src[out_e - 1u] == '\n') ? (out_e - 1u) : out_e;
                        uint32_t total_out_nl = 0;
                        for (uint32_t p = out_s; p < body_out_e; p++) if (h_ts_src[p] == '\n') total_out_nl++;
                        uint32_t raw_c_end = c.src_off + c.src_len;
                        if (raw_c_end > fend) raw_c_end = fend;
                        uint32_t total_raw_nl = 0;
                        for (uint32_t p = c.src_off; p < raw_c_end; p++) if (vfs_data[p] == '\n') total_raw_nl++;

                        uint32_t phys_nl_in_chunk = nl_in_out;
                        uint32_t vfs_line_hint = c.src_off;
                        if (total_out_nl < total_raw_nl) {
                            phys_nl_in_chunk = map_out_nl_to_phys_nl(
                                vfs_data.data(), c.src_off, raw_c_end - c.src_off, nl_in_out, vfs_line_hint);
                        } else {
                            vfs_line_hint = advance_phys_newlines(vfs_data.data(), c.src_off, fend, nl_in_out);
                        }
                        rd.line = c.line_start + phys_nl_in_chunk;

                        uint32_t pline = 1, pcol = 1, raw_ls = 0, raw_le = 0;
                        locate_in_vfs_file(vfs_data, fe, vfs_line_hint, pline, pcol, raw_ls, raw_le);

                        uint32_t out_col = (clamped_pp - pp_line_s) + 1u;
                        if (nl_in_out == 0 && c.src_off > raw_ls) {
                            out_col += (c.src_off - raw_ls);
                        }
                        uint32_t min_raw_pos = (nl_in_out == 0) ? c.src_off : raw_ls;
                        rd.col = snap_col_on_raw_line(
                            vfs_data.data(), raw_ls, raw_le, min_raw_pos,
                            h_ts_src.data(), pp_line_s, pp_line_e,
                            clamped_pp, rec.tok_len, out_col);

                        if (raw_le >= raw_ls && raw_le <= vfs_data.size()) {
                            rd.raw_line.assign(vfs_data.data() + raw_ls, raw_le - raw_ls);
                            rd.has_raw_line = true;
                        }
                    }
                } else {
                    rd.line = c.line_start;
                    rd.col  = 1u;
                }
            }
        } else {
            rd.file = "<input>";
            rd.line = (rec.line_override > 0u) ? rec.line_override : 1u;
            rd.col  = (rec.col_override > 0u)  ? rec.col_override  : 1u;
        }

        if (rec.line_override > 0u && rec.stage != DSTG_PP_RAW) rd.line = rec.line_override;
        if (rec.col_override > 0u && rec.stage != DSTG_PP_RAW)  rd.col  = rec.col_override;

        resolved.push_back(std::move(rd));
    }

    // Deterministic sort by (tu_id, stage, line, col, severity desc)
    std::stable_sort(resolved.begin(), resolved.end(), [](const ResolvedDiag& a, const ResolvedDiag& b) {
        if (a.tu_id != b.tu_id) return a.tu_id < b.tu_id;
        if (a.stage != b.stage) return a.stage < b.stage;
        if (a.line != b.line)   return a.line < b.line;
        if (a.col != b.col)     return a.col < b.col;
        return a.severity > b.severity;
    });

    // Deduplicate identical (tu_id, file, line, msg) and cap cascading errors per (tu_id, file, line) to 2
    std::unordered_set<std::string> seen_exact;
    std::unordered_map<std::string, uint32_t> line_err_count;
    bool any_error = false;

    for (const auto& d : resolved) {
        if (d.severity == DIAG_ERROR) {
            any_error = true;
            if (d.tu_id < num_tus && d.tu_id < tu_failed.size()) {
                tu_failed[d.tu_id] = 1u;
            }
        }

        std::string line_key = std::to_string(d.tu_id) + "|" + d.file + "|" + std::to_string(d.line);
        std::string exact_key = line_key + "|" + std::to_string((unsigned)d.severity) + "|" + d.msg;
        if (!seen_exact.insert(exact_key).second) continue;
        if (d.severity == DIAG_ERROR) {
            uint32_t& lc = line_err_count[line_key];
            if (lc >= 2u) continue;
            lc++;
        }

        const char* sev_str = (d.severity == DIAG_ERROR)   ? "error" :
                              (d.severity == DIAG_WARNING) ? "warning" : "note";
        fprintf(stderr, "%s:%u:%u: %s: %s\n",
                d.file.c_str(), d.line, d.col, sev_str, d.msg.c_str());
        print_caret_snippet(d);
    }

    if (raw_cnt > diag.cap) {
        fprintf(stderr, "gpucc: note: %u additional diagnostic(s) suppressed\n", raw_cnt - diag.cap);
    }
    fflush(stderr);
    return any_error;
}
