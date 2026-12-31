#pragma once
#include <cstddef>
#include <cstdint>
#include <string>
#include <sys/stat.h>
#include <vector>

namespace host_elf {

// Exact filesystem identity signature for sound mtime+size+ino cache validation
struct FileStatSig {
    std::string path;
    dev_t  st_dev     = 0;
    ino_t  st_ino     = 0;
    off_t  st_size    = 0;
    time_t mtime_sec  = 0;
    long   mtime_nsec = 0;

    bool capture(const std::string& p);
    bool matches_disk() const;
    bool equals(const FileStatSig& o) const {
        return st_dev == o.st_dev && st_ino == o.st_ino &&
               st_size == o.st_size && mtime_sec == o.mtime_sec &&
               mtime_nsec == o.mtime_nsec;
    }
};

struct ArMemberDesc {
    std::string name;           // Raw archive member name (may be relative path for thin archives)
    std::string resolved_path;  // Disk path for thin archive members (empty for normal archives)
    std::string basename;       // Basename component (e.g., "cmdline.o")
    size_t      data_offset = 0; // Offset within archive buffer (normal archive only)
    size_t      size        = 0; // Byte size of member payload
    uint64_t    hdr_offset  = 0; // Offset of the 60-byte ar header in the .a file (for symtab lookup)
};

struct ArSymEntry {
    std::string name;
    uint32_t    member_idx = 0; // Index into ParsedArchive::members
};

struct ParsedArchive {
    bool is_thin = false;
    std::vector<ArMemberDesc> members;
    std::vector<ArSymEntry>   symtab;
};

// Check magic header bytes
bool is_gnu_archive_magic(const uint8_t* data, size_t size);
bool is_gnu_thin_archive_magic(const uint8_t* data, size_t size);
bool is_elf64_magic(const uint8_t* data, size_t size);

// Parse a GNU normal ("!<arch>\n") or thin ("!<thin>\n") archive from memory.
// archive_path is used to resolve relative member paths inside thin archives.
bool parse_gnu_archive(
    const uint8_t* data,
    size_t size,
    const std::string& archive_path,
    ParsedArchive& out,
    std::string* err_out = nullptr);

// Utility: read an entire regular file into a byte vector.
bool read_whole_file(const std::string& path, std::vector<uint8_t>& out);

// Canonicalize path for cache key (falls back to weakly_canonical / input path).
std::string canonicalize_link_path(const std::string& path);

} // namespace host_elf
