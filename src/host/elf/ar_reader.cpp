#include "host/elf/ar_reader.hpp"
#include <cctype>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <unistd.h>
#include <unordered_map>

namespace host_elf {

namespace {

uint32_t read_be32(const uint8_t* p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8)  |  (uint32_t)p[3];
}

uint64_t read_be64(const uint8_t* p) {
    return ((uint64_t)read_be32(p) << 32) | (uint64_t)read_be32(p + 4);
}

std::string path_basename(const std::string& p) {
    size_t slash = p.find_last_of('/');
    return (slash == std::string::npos) ? p : p.substr(slash + 1);
}

std::string dirname_of(const std::string& p) {
    size_t slash = p.find_last_of('/');
    if (slash == std::string::npos) return ".";
    if (slash == 0) return "/";
    return p.substr(0, slash);
}

} // namespace

bool FileStatSig::capture(const std::string& p) {
    struct stat st{};
    if (::stat(p.c_str(), &st) != 0) return false;
    path       = p;
    st_dev     = st.st_dev;
    st_ino     = st.st_ino;
    st_size    = st.st_size;
    mtime_sec  = st.st_mtim.tv_sec;
    mtime_nsec = st.st_mtim.tv_nsec;
    return true;
}

bool FileStatSig::matches_disk() const {
    if (path.empty()) return false;
    struct stat st{};
    if (::stat(path.c_str(), &st) != 0) return false;
    return st.st_dev == st_dev &&
           st.st_ino == st_ino &&
           st.st_size == st_size &&
           st.st_mtim.tv_sec == mtime_sec &&
           st.st_mtim.tv_nsec == mtime_nsec;
}

bool is_gnu_archive_magic(const uint8_t* data, size_t size) {
    return data && size >= 8 &&
           (memcmp(data, "!<arch>\n", 8) == 0 || memcmp(data, "!<thin>\n", 8) == 0);
}

bool is_gnu_thin_archive_magic(const uint8_t* data, size_t size) {
    return data && size >= 8 && memcmp(data, "!<thin>\n", 8) == 0;
}

bool is_elf64_magic(const uint8_t* data, size_t size) {
    return data && size >= 16 &&
           data[0] == 0x7f && data[1] == 'E' && data[2] == 'L' && data[3] == 'F' &&
           data[4] == 2; // ELFCLASS64
}

bool read_whole_file(const std::string& path, std::vector<uint8_t>& out) {
    int fd = ::open(path.c_str(), O_RDONLY);
    if (fd < 0) return false;
    struct stat st{};
    if (::fstat(fd, &st) != 0 || st.st_size < 0) {
        ::close(fd);
        return false;
    }
    out.resize((size_t)st.st_size);
    size_t done = 0;
    while (done < out.size()) {
        ssize_t r = ::read(fd, out.data() + done, out.size() - done);
        if (r <= 0) {
            ::close(fd);
            return false;
        }
        done += (size_t)r;
    }
    ::close(fd);
    return true;
}

std::string canonicalize_link_path(const std::string& path) {
    std::error_code ec;
    std::filesystem::path cp = std::filesystem::canonical(path, ec);
    if (!ec) return cp.string();
    ec.clear();
    cp = std::filesystem::weakly_canonical(path, ec);
    if (!ec) return cp.string();
    return path;
}

bool parse_gnu_archive(
    const uint8_t* data,
    size_t size,
    const std::string& archive_path,
    ParsedArchive& out,
    std::string* err_out)
{
    out = {};
    if (!is_gnu_archive_magic(data, size)) {
        if (err_out) *err_out = "invalid GNU archive magic";
        return false;
    }
    out.is_thin = is_gnu_thin_archive_magic(data, size);

    const char* longnames = nullptr;
    size_t longnames_sz = 0;

    // Defer symtab parsing until after member headers are collected so we can map
    // header_offset -> member_idx cleanly.
    const uint8_t* sym32_ptr = nullptr;
    size_t         sym32_sz  = 0;
    const uint8_t* sym64_ptr = nullptr;
    size_t         sym64_sz  = 0;

    std::unordered_map<uint64_t, uint32_t> off_to_member;
    std::string ar_dir = dirname_of(archive_path);

    size_t pos = 8;
    while (pos + 60 <= size) {
        uint64_t hdr_off = (uint64_t)pos;
        const char* hdr = reinterpret_cast<const char*>(data + pos);
        if (hdr[58] != '`' || hdr[59] != '\n') {
            if (err_out) *err_out = "corrupt ar member header magic";
            return false;
        }
        char sz_buf[11];
        memcpy(sz_buf, hdr + 48, 10);
        sz_buf[10] = '\0';
        size_t msz = (size_t)strtoull(sz_buf, nullptr, 10);
        pos += 60;

        bool is_sym32 = (hdr[0] == '/' && hdr[1] == ' ');
        bool is_long  = (hdr[0] == '/' && hdr[1] == '/' && (hdr[2] == ' ' || hdr[2] == '\0'));
        bool is_sym64 = (memcmp(hdr, "/SYM64/", 7) == 0 && (hdr[7] == ' ' || hdr[7] == '\0'));

        if (is_sym32 || is_sym64 || is_long) {
            if (msz > size - pos) {
                if (err_out) *err_out = "truncated ar special member";
                return false;
            }
            if (is_sym32) {
                sym32_ptr = data + pos;
                sym32_sz  = msz;
            } else if (is_sym64) {
                sym64_ptr = data + pos;
                sym64_sz  = msz;
            } else if (is_long) {
                longnames    = reinterpret_cast<const char*>(data + pos);
                longnames_sz = msz;
            }
            pos += msz;
            if (pos & 1u) pos++;
            continue;
        }

        // Decode regular member name
        std::string mname;
        if (hdr[0] == '/' && std::isdigit((unsigned char)hdr[1])) {
            size_t loff = (size_t)strtoull(hdr + 1, nullptr, 10);
            if (!longnames || loff >= longnames_sz) {
                if (err_out) *err_out = "out-of-bounds ar extended filename offset";
                return false;
            }
            // GNU ar '//' entries are delimited by '\n' (usually "/\n").
            // Thin archive paths contain '/' directory separators, so scan to '\n'!
            size_t end = loff;
            while (end < longnames_sz && longnames[end] != '\n' && longnames[end] != '\0') end++;
            while (end > loff && (longnames[end - 1] == '\r' || longnames[end - 1] == ' ')) end--;
            if (end > loff && longnames[end - 1] == '/') end--;
            mname.assign(longnames + loff, end - loff);
        } else if (memcmp(hdr, "#1/", 3) == 0) {
            // BSD-style extended name (rare on Linux, supported for completeness)
            size_t nlen = (size_t)strtoull(hdr + 3, nullptr, 10);
            if (out.is_thin || nlen > msz || msz > size - pos) {
                if (err_out) *err_out = "invalid BSD ar extended name";
                return false;
            }
            size_t real_len = nlen;
            while (real_len > 0 && data[pos + real_len - 1] == '\0') real_len--;
            mname.assign(reinterpret_cast<const char*>(data + pos), real_len);
            pos += nlen;
            msz -= nlen;
        } else {
            size_t end = 16;
            while (end > 0 && hdr[end - 1] == ' ') end--;
            if (end > 0 && hdr[end - 1] == '/') end--;
            mname.assign(hdr, end);
        }

        ArMemberDesc md;
        md.name       = mname;
        md.basename   = path_basename(mname);
        md.size       = msz;
        md.hdr_offset = hdr_off;

        if (out.is_thin) {
            // Thin archive: member payload is NOT inline in the .a file!
            md.data_offset = 0;
            if (!mname.empty() && mname[0] == '/') {
                md.resolved_path = mname;
            } else if (ar_dir == ".") {
                md.resolved_path = mname;
            } else {
                md.resolved_path = ar_dir + "/" + mname;
            }
        } else {
            if (msz > size - pos) {
                if (err_out) *err_out = "truncated ar member '" + mname + "'";
                return false;
            }
            md.data_offset = pos;
            pos += msz;
            if (pos & 1u) pos++;
        }

        uint32_t midx = (uint32_t)out.members.size();
        off_to_member[hdr_off] = midx;
        out.members.push_back(std::move(md));
    }

    // Parse symbol table (/SYM64/ preferred over / if both present)
    if (sym64_ptr && sym64_sz >= 8) {
        uint64_t nsyms = read_be64(sym64_ptr);
        if (nsyms <= (sym64_sz - 8) / 8) {
            const uint8_t* offs = sym64_ptr + 8;
            const char* strs = reinterpret_cast<const char*>(sym64_ptr + 8 + nsyms * 8);
            const char* strs_end = reinterpret_cast<const char*>(sym64_ptr + sym64_sz);
            out.symtab.reserve((size_t)nsyms);
            const char* cur = strs;
            for (uint64_t i = 0; i < nsyms && cur < strs_end; i++) {
                const char* nul = static_cast<const char*>(memchr(cur, '\0', (size_t)(strs_end - cur)));
                if (!nul) break;
                uint64_t moff = read_be64(offs + i * 8);
                auto it = off_to_member.find(moff);
                if (it != off_to_member.end()) {
                    out.symtab.push_back(ArSymEntry{std::string(cur, (size_t)(nul - cur)), it->second});
                }
                cur = nul + 1;
            }
        }
    } else if (sym32_ptr && sym32_sz >= 4) {
        uint32_t nsyms = read_be32(sym32_ptr);
        if (nsyms <= (sym32_sz - 4) / 4) {
            const uint8_t* offs = sym32_ptr + 4;
            const char* strs = reinterpret_cast<const char*>(sym32_ptr + 4 + (size_t)nsyms * 4);
            const char* strs_end = reinterpret_cast<const char*>(sym32_ptr + sym32_sz);
            out.symtab.reserve(nsyms);
            const char* cur = strs;
            for (uint32_t i = 0; i < nsyms && cur < strs_end; i++) {
                const char* nul = static_cast<const char*>(memchr(cur, '\0', (size_t)(strs_end - cur)));
                if (!nul) break;
                uint32_t moff = read_be32(offs + (size_t)i * 4);
                auto it = off_to_member.find((uint64_t)moff);
                if (it != off_to_member.end()) {
                    out.symtab.push_back(ArSymEntry{std::string(cur, (size_t)(nul - cur)), it->second});
                }
                cur = nul + 1;
            }
        }
    }

    return true;
}

} // namespace host_elf
