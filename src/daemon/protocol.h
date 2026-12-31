#ifndef GPUCC_DAEMON_PROTOCOL_H
#define GPUCC_DAEMON_PROTOCOL_H

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define GPUCC_DAEMON_MAGIC 0x47505543u /* "GPUC" */
#define GPUCC_DCMD_COMPILE 1u
#define GPUCC_DCMD_STOP    2u

static const char *const GPUCC_DAEMON_ENV_KEYS[] = {
    "GPUCC_TRACE",
    "GPUCC_NO_PCH",
    "GPUCC_MAX_PCHS",
    "GPUCC_NO_COMP_PCH",
    "GPUCC_KEEP_ASM",
    "GPUCC_NO_INPROC_ASM",
    "GPUCC_NO_TAIL_SCHED",
    "GPUCC_DISK_THREADS",
};

#define GPUCC_DAEMON_ENV_KEY_COUNT \
    (sizeof(GPUCC_DAEMON_ENV_KEYS) / sizeof(GPUCC_DAEMON_ENV_KEYS[0]))

static inline void gpucc_default_daemon_sock(char *buf, size_t buf_sz) {
    const char *env_s = getenv("GPUCC_DAEMON_SOCK");
    if (env_s && env_s[0]) {
        snprintf(buf, buf_sz, "%s", env_s);
    } else {
        snprintf(buf, buf_sz, "/tmp/gpucc_daemon_%u.sock", (unsigned)getuid());
    }
}

static inline int gpucc_write_all_fd(int fd, const void *buf, size_t n) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < n) {
        ssize_t w = write(fd, p + done, n - done);
        if (w < 0) {
            if (errno == EINTR) continue;
            return 0;
        }
        if (w == 0) return 0;
        done += (size_t)w;
    }
    return 1;
}

static inline int gpucc_read_all_fd(int fd, void *buf, size_t n) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < n) {
        ssize_t r = read(fd, p + done, n - done);
        if (r < 0) {
            if (errno == EINTR) continue;
            return 0;
        }
        if (r == 0) return 0;
        done += (size_t)r;
    }
    return 1;
}

static inline int gpucc_read_u32_fd(int fd, uint32_t *out) {
    uint8_t t[4];
    if (!gpucc_read_all_fd(fd, t, 4)) return 0;
    *out = (uint32_t)t[0] | ((uint32_t)t[1] << 8) |
           ((uint32_t)t[2] << 16) | ((uint32_t)t[3] << 24);
    return 1;
}

static inline int gpucc_connect_daemon_sock(const char *sock_path) {
    size_t slen = strlen(sock_path);
    struct sockaddr_un addr;
    if (slen >= sizeof(addr.sun_path)) return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path, sock_path, slen + 1);
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

#endif /* GPUCC_DAEMON_PROTOCOL_H */
