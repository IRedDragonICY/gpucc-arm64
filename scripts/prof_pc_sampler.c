/*
 * prof_pc_sampler.c - Zero-dependency POSIX ITIMER_PROF / SIGPROF statistical
 * PC-sampling LD_PRELOAD profiler for Linux x86-64 (and aarch64).
 *
 * Build:
 *   gcc -O2 -Wall -Wextra -shared -fPIC scripts/prof_pc_sampler.c -ldl -o libgpucc_pcsample.so
 *
 * Environment variables:
 *   GPUCC_PCSAMPLE_OUT   Output JSON path. If unset or empty, profiler is inert.
 *   GPUCC_PCSAMPLE_USEC  ITIMER_PROF interval in microseconds (default: 250).
 *
 * Signal handler is strictly async-signal-safe and lock-free (C11 atomics,
 * fixed open-addressing table, zero heap allocations or libc calls).
 * Destructor resolves PIE (ET_DYN), non-PIE (ET_EXEC), and shared library
 * load biases via dl_iterate_phdr() + /proc/self/maps fallback and emits JSON.
 */

#define _GNU_SOURCE

#include <dlfcn.h>
#include <elf.h>
#include <errno.h>
#include <link.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>

#define PC_TABLE_BITS 16u
#define PC_TABLE_SIZE (1u << PC_TABLE_BITS)
#define PC_TABLE_MASK (PC_TABLE_SIZE - 1u)
#define PC_MAX_PROBE  128u
#define MAX_SEGMENTS  2048u

struct pc_slot {
    _Atomic uint64_t pc;
    _Atomic uint32_t count;
};

struct exec_segment {
    uint64_t start;
    uint64_t end;
    uint64_t load_bias;
    uint64_t pgoff;
    int from_phdr;
    int is_main;
    char path[512];
};

static struct pc_slot g_table[PC_TABLE_SIZE];
static _Atomic int g_active = 0;
static _Atomic uint64_t g_total_samples = 0;
static _Atomic uint64_t g_overflow_samples = 0;

static char g_out_path[1024];
static unsigned long g_interval_usec = 250;
static pid_t g_owner_pid = 0;
static struct timespec g_cpu_start;
static struct timespec g_wall_start;
static struct sigaction g_old_sa;
static int g_armed = 0;

static struct exec_segment g_segs[MAX_SEGMENTS];
static size_t g_num_segs = 0;
static char g_self_exe[512];

static void sigprof_handler(int sig, siginfo_t *si, void *ucontext) {
    (void)sig;
    (void)si;
    if (!atomic_load_explicit(&g_active, memory_order_relaxed)) {
        return;
    }

    uint64_t rip = 0;
#if defined(__x86_64__)
    if (ucontext) {
        const ucontext_t *uc = (const ucontext_t *)ucontext;
        rip = (uint64_t)uc->uc_mcontext.gregs[REG_RIP];
    }
#elif defined(__aarch64__)
    if (ucontext) {
        const ucontext_t *uc = (const ucontext_t *)ucontext;
        rip = (uint64_t)uc->uc_mcontext.pc;
    }
#else
    (void)ucontext;
#endif

    atomic_fetch_add_explicit(&g_total_samples, 1, memory_order_relaxed);
    if (rip == 0) {
        return;
    }

    uint32_t idx = (uint32_t)((rip * 11400714819323198485ULL) >> (64u - PC_TABLE_BITS)) & PC_TABLE_MASK;
    for (uint32_t step = 0; step < PC_MAX_PROBE; step++) {
        struct pc_slot *slot = &g_table[idx];
        uint64_t cur = atomic_load_explicit(&slot->pc, memory_order_relaxed);
        if (cur == rip) {
            atomic_fetch_add_explicit(&slot->count, 1, memory_order_relaxed);
            return;
        }
        if (cur == 0) {
            uint64_t expected = 0;
            if (atomic_compare_exchange_strong_explicit(
                    &slot->pc, &expected, rip,
                    memory_order_relaxed, memory_order_relaxed) ||
                expected == rip) {
                atomic_fetch_add_explicit(&slot->count, 1, memory_order_relaxed);
                return;
            }
        }
        idx = (idx + 1u) & PC_TABLE_MASK;
    }

    atomic_fetch_add_explicit(&g_overflow_samples, 1, memory_order_relaxed);
}

static int phdr_callback(struct dl_phdr_info *info, size_t size, void *data) {
    (void)size;
    (void)data;
    int is_main = (!info->dlpi_name || info->dlpi_name[0] == '\0');
    const char *path = is_main ? g_self_exe : info->dlpi_name;
    uint64_t bias = (uint64_t)info->dlpi_addr;

    for (ElfW(Half) i = 0; i < info->dlpi_phnum; i++) {
        const ElfW(Phdr) *ph = &info->dlpi_phdr[i];
        if (ph->p_type != PT_LOAD || (ph->p_flags & PF_X) == 0 || ph->p_memsz == 0) {
            continue;
        }
        if (g_num_segs >= MAX_SEGMENTS) {
            return 0;
        }
        struct exec_segment *seg = &g_segs[g_num_segs++];
        seg->start = bias + (uint64_t)ph->p_vaddr;
        seg->end = seg->start + (uint64_t)ph->p_memsz;
        seg->load_bias = bias;
        seg->pgoff = (uint64_t)ph->p_offset;
        seg->from_phdr = 1;
        seg->is_main = is_main;
        snprintf(seg->path, sizeof(seg->path), "%s", path ? path : "");
    }
    return 0;
}

static void collect_proc_maps_fallback(void) {
    FILE *fp = fopen("/proc/self/maps", "r");
    if (!fp) {
        return;
    }
    char line[1024];
    while (fgets(line, sizeof(line), fp)) {
        unsigned long long start = 0, end = 0, pgoff = 0, inode = 0;
        char perms[8] = {0};
        char dev[32] = {0};
        int path_pos = 0;
        int n = sscanf(line, "%llx-%llx %7s %llx %31s %llu %n",
                       &start, &end, perms, &pgoff, dev, &inode, &path_pos);
        if (n < 6 || strchr(perms, 'x') == NULL) {
            continue;
        }
        if (g_num_segs >= MAX_SEGMENTS) {
            break;
        }
        const char *p = (path_pos > 0) ? (line + path_pos) : "";
        while (*p == ' ' || *p == '\t') {
            p++;
        }
        char pathbuf[512];
        size_t len = strlen(p);
        while (len > 0 && (p[len - 1] == '\n' || p[len - 1] == '\r')) {
            len--;
        }
        if (len >= sizeof(pathbuf)) {
            len = sizeof(pathbuf) - 1;
        }
        memcpy(pathbuf, p, len);
        pathbuf[len] = '\0';

        /* Skip ranges already covered by dl_iterate_phdr */
        int covered = 0;
        for (size_t i = 0; i < g_num_segs; i++) {
            if (g_segs[i].from_phdr && start >= g_segs[i].start && end <= g_segs[i].end) {
                covered = 1;
                break;
            }
        }
        if (covered) {
            continue;
        }

        struct exec_segment *seg = &g_segs[g_num_segs++];
        seg->start = (uint64_t)start;
        seg->end = (uint64_t)end;
        seg->load_bias = 0;
        seg->pgoff = (uint64_t)pgoff;
        seg->from_phdr = 0;
        seg->is_main = (g_self_exe[0] != '\0' && strcmp(pathbuf, g_self_exe) == 0);
        snprintf(seg->path, sizeof(seg->path), "%s", pathbuf[0] ? pathbuf : "[anon]");
    }
    fclose(fp);
}

static const struct exec_segment *find_segment(uint64_t pc) {
    /* Prefer exact dl_iterate_phdr segments first (handles both PIE and non-PIE). */
    for (size_t i = 0; i < g_num_segs; i++) {
        if (g_segs[i].from_phdr && pc >= g_segs[i].start && pc < g_segs[i].end) {
            return &g_segs[i];
        }
    }
    for (size_t i = 0; i < g_num_segs; i++) {
        if (!g_segs[i].from_phdr && pc >= g_segs[i].start && pc < g_segs[i].end) {
            return &g_segs[i];
        }
    }
    return NULL;
}

static void write_json_escaped(FILE *fp, const char *s) {
    fputc('"', fp);
    if (s) {
        for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
            unsigned char c = *p;
            if (c == '"' || c == '\\') {
                fputc('\\', fp);
                fputc((int)c, fp);
            } else if (c == '\n') {
                fputs("\\n", fp);
            } else if (c == '\r') {
                fputs("\\r", fp);
            } else if (c == '\t') {
                fputs("\\t", fp);
            } else if (c < 0x20) {
                fprintf(fp, "\\u%04x", (unsigned)c);
            } else {
                fputc((int)c, fp);
            }
        }
    }
    fputc('"', fp);
}

static double timespec_diff_ms(const struct timespec *a, const struct timespec *b) {
    double sec = (double)(b->tv_sec - a->tv_sec);
    double nsec = (double)(b->tv_nsec - a->tv_nsec);
    return sec * 1000.0 + nsec / 1e6;
}

__attribute__((constructor))
static void gpucc_pcsample_init(void) {
    const char *out = getenv("GPUCC_PCSAMPLE_OUT");
    if (!out || out[0] == '\0') {
        return;
    }
    snprintf(g_out_path, sizeof(g_out_path), "%s", out);

    const char *usec_env = getenv("GPUCC_PCSAMPLE_USEC");
    if (usec_env && usec_env[0] != '\0') {
        char *endp = NULL;
        unsigned long val = strtoul(usec_env, &endp, 10);
        if (endp && endp != usec_env && val >= 50 && val <= 1000000) {
            g_interval_usec = val;
        }
    }

    g_owner_pid = getpid();
    atomic_store_explicit(&g_total_samples, 0, memory_order_relaxed);
    atomic_store_explicit(&g_overflow_samples, 0, memory_order_relaxed);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = sigprof_handler;
    sa.sa_flags = SA_SIGINFO | SA_RESTART;
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGPROF, &sa, &g_old_sa) != 0) {
        return;
    }

    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &g_cpu_start);
    clock_gettime(CLOCK_MONOTONIC, &g_wall_start);
    atomic_store_explicit(&g_active, 1, memory_order_release);

    struct itimerval it;
    it.it_interval.tv_sec = (time_t)(g_interval_usec / 1000000UL);
    it.it_interval.tv_usec = (suseconds_t)(g_interval_usec % 1000000UL);
    it.it_value = it.it_interval;
    if (setitimer(ITIMER_PROF, &it, NULL) == 0) {
        g_armed = 1;
    } else {
        atomic_store_explicit(&g_active, 0, memory_order_release);
    }
}

__attribute__((destructor))
static void gpucc_pcsample_fini(void) {
    if (!g_armed) {
        return;
    }

    struct itimerval zero;
    memset(&zero, 0, sizeof(zero));
    setitimer(ITIMER_PROF, &zero, NULL);
    atomic_store_explicit(&g_active, 0, memory_order_release);
    sigaction(SIGPROF, &g_old_sa, NULL);
    g_armed = 0;

    if (getpid() != g_owner_pid) {
        return;
    }

    struct timespec cpu_end, wall_end;
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &cpu_end);
    clock_gettime(CLOCK_MONOTONIC, &wall_end);
    double cpu_ms = timespec_diff_ms(&g_cpu_start, &cpu_end);
    double wall_ms = timespec_diff_ms(&g_wall_start, &wall_end);

    ssize_t exelen = readlink("/proc/self/exe", g_self_exe, sizeof(g_self_exe) - 1);
    if (exelen > 0) {
        g_self_exe[exelen] = '\0';
    } else {
        g_self_exe[0] = '\0';
    }

    g_num_segs = 0;
    dl_iterate_phdr(phdr_callback, NULL);
    collect_proc_maps_fallback();

    FILE *fp = fopen(g_out_path, "w");
    if (!fp) {
        return;
    }

    uint64_t total_samples = atomic_load_explicit(&g_total_samples, memory_order_relaxed);
    uint64_t overflow_samples = atomic_load_explicit(&g_overflow_samples, memory_order_relaxed);

    fprintf(fp, "{\n");
    fprintf(fp, "  \"pid\": %ld,\n", (long)g_owner_pid);
    fprintf(fp, "  \"exe\": ");
    write_json_escaped(fp, g_self_exe);
    fprintf(fp, ",\n");
    fprintf(fp, "  \"interval_usec\": %lu,\n", g_interval_usec);
    fprintf(fp, "  \"cpu_ms\": %.4f,\n", cpu_ms);
    fprintf(fp, "  \"wall_ms\": %.4f,\n", wall_ms);
    fprintf(fp, "  \"total_samples\": %llu,\n", (unsigned long long)total_samples);
    fprintf(fp, "  \"overflow_samples\": %llu,\n", (unsigned long long)overflow_samples);

    fprintf(fp, "  \"maps\": [\n");
    for (size_t i = 0; i < g_num_segs; i++) {
        const struct exec_segment *seg = &g_segs[i];
        fprintf(fp,
                "    {\"start\": \"0x%llx\", \"end\": \"0x%llx\", \"load_bias\": \"0x%llx\", "
                "\"pgoff\": \"0x%llx\", \"from_phdr\": %s, \"is_main\": %s, \"path\": ",
                (unsigned long long)seg->start,
                (unsigned long long)seg->end,
                (unsigned long long)seg->load_bias,
                (unsigned long long)seg->pgoff,
                seg->from_phdr ? "true" : "false",
                seg->is_main ? "true" : "false");
        write_json_escaped(fp, seg->path);
        fprintf(fp, "}%s\n", (i + 1 < g_num_segs) ? "," : "");
    }
    fprintf(fp, "  ],\n");

    fprintf(fp, "  \"samples\": [\n");
    int first = 1;
    for (size_t i = 0; i < PC_TABLE_SIZE; i++) {
        uint64_t pc = atomic_load_explicit(&g_table[i].pc, memory_order_relaxed);
        uint32_t cnt = atomic_load_explicit(&g_table[i].count, memory_order_relaxed);
        if (pc == 0 || cnt == 0) {
            continue;
        }
        const struct exec_segment *seg = find_segment(pc);
        uint64_t vaddr = pc;
        int is_main = 0;
        const char *mod_path = "[unknown]";
        if (seg) {
            if (seg->from_phdr) {
                vaddr = pc - seg->load_bias;
            } else {
                vaddr = (pc - seg->start) + seg->pgoff;
            }
            is_main = seg->is_main;
            mod_path = seg->path;
        }

        const char *dlsym_name = "";
        if (!is_main) {
            Dl_info dli;
            if (dladdr((void *)(uintptr_t)pc, &dli) != 0 && dli.dli_sname) {
                dlsym_name = dli.dli_sname;
            }
        }

        if (!first) {
            fprintf(fp, ",\n");
        }
        first = 0;
        fprintf(fp, "    {\"pc\": \"0x%llx\", \"vaddr\": \"0x%llx\", \"count\": %u, \"is_main\": %s, \"module\": ",
                (unsigned long long)pc,
                (unsigned long long)vaddr,
                (unsigned)cnt,
                is_main ? "true" : "false");
        write_json_escaped(fp, mod_path);
        fprintf(fp, ", \"dlsym\": ");
        write_json_escaped(fp, dlsym_name);
        fprintf(fp, "}");
    }
    fprintf(fp, "\n  ]\n}\n");
    fclose(fp);
}
