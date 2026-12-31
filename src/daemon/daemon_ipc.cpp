#include "daemon/daemon_ipc.hpp"
#include "daemon/daemon_state.hpp"
#include "daemon/protocol.h"
#include "driver/cli.hpp"
#include "driver/wave_runner.hpp"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cuda_runtime.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <unistd.h>
#include <utility>
#include <vector>

namespace {

void write_u32(std::vector<uint8_t>& b, uint32_t v) {
    uint8_t t[4] = {(uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16), (uint8_t)(v >> 24)};
    b.insert(b.end(), t, t + 4);
}

void write_str(std::vector<uint8_t>& b, const std::string& s) {
    write_u32(b, (uint32_t)s.size());
    b.insert(b.end(), s.begin(), s.end());
}

bool read_u32_fd(int fd, uint32_t& out) {
    return gpucc_read_u32_fd(fd, &out) != 0;
}

bool read_str_fd(int fd, std::string& out) {
    uint32_t len = 0;
    if (!read_u32_fd(fd, len) || len > (64u << 20)) return false;
    out.resize(len);
    if (len > 0 && !gpucc_read_all_fd(fd, &out[0], len)) return false;
    return true;
}

int read_str_fd_timeout(int fd, std::string& out, int64_t deadline_ms) {
    uint32_t len = 0;
    int r = gpucc_read_u32_fd_timeout(fd, &len, deadline_ms);
    if (r != 1) return r;
    if (len > (64u << 20)) return 0;
    out.resize(len);
    if (len > 0) {
        r = gpucc_read_all_fd_timeout(fd, &out[0], len, deadline_ms);
        if (r != 1) return r;
    }
    return 1;
}

} // namespace

std::string default_daemon_sock() {
    char buf[256];
    gpucc_default_daemon_sock(buf, sizeof(buf));
    return std::string(buf);
}

int run_daemon_client(int argc, char** argv, const std::string& sock_path, bool stop_cmd) {
    int timeout_ms = gpucc_default_timeout_ms();
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--timeout-ms") == 0 && i + 1 < argc) {
            timeout_ms = gpucc_parse_timeout_ms(argv[++i]);
        } else if (strncmp(argv[i], "--timeout-ms=", 13) == 0) {
            timeout_ms = gpucc_parse_timeout_ms(argv[i] + 13);
        }
    }

    int fd = -1;
    if (stop_cmd) {
        fd = gpucc_connect_daemon_sock(sock_path.c_str());
    } else {
        char exe_path[4096];
        ssize_t el = ::readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
        if (el > 0) exe_path[el] = '\0';
        fd = gpucc_connect_or_spawn_daemon(sock_path.c_str(), (el > 0) ? exe_path : nullptr);
    }
    if (fd < 0) {
        if (stop_cmd) {
            gpucc_unlink_daemon_lock(sock_path.c_str());
            return 0;
        }
        fprintf(stderr, "gpucc --client: cannot connect to daemon at %s\n", sock_path.c_str());
        return 1;
    }

    std::vector<uint8_t> req;
    req.reserve(1024);
    write_u32(req, GPUCC_DAEMON_MAGIC);
    write_u32(req, stop_cmd ? GPUCC_DCMD_STOP : GPUCC_DCMD_COMPILE);

    if (!stop_cmd) {
        char cwdbuf[4096];
        std::string cwd = ::getcwd(cwdbuf, sizeof(cwdbuf)) ? cwdbuf : ".";
        write_str(req, cwd);

        std::vector<std::pair<std::string, std::string>> envs;
        for (size_t i = 0; i < GPUCC_DAEMON_ENV_KEY_COUNT; i++) {
            if (const char* v = getenv(GPUCC_DAEMON_ENV_KEYS[i])) envs.emplace_back(GPUCC_DAEMON_ENV_KEYS[i], v);
        }
        write_u32(req, (uint32_t)envs.size());
        for (const auto& kv : envs) { write_str(req, kv.first); write_str(req, kv.second); }

        write_u32(req, (uint32_t)argc);
        for (int i = 0; i < argc; i++) write_str(req, argv[i]);
    }

    int64_t deadline_ms = (timeout_ms > 0) ? (gpucc_now_ms() + (int64_t)timeout_ms) : 0;

    int wr = gpucc_write_all_fd_timeout(fd, req.data(), req.size(), deadline_ms);
    if (wr != 1) {
        ::close(fd);
        if (wr < 0) {
            gpucc_kill_wedged_daemon(sock_path.c_str(), timeout_ms);
            _exit(124);
        }
        return 1;
    }

    uint32_t rc_u = 1;
    std::string out_s, err_s;
    int r1 = gpucc_read_u32_fd_timeout(fd, &rc_u, deadline_ms);
    int r2 = (r1 == 1) ? read_str_fd_timeout(fd, out_s, deadline_ms) : r1;
    int r3 = (r2 == 1) ? read_str_fd_timeout(fd, err_s, deadline_ms) : r2;
    if (r3 != 1) {
        ::close(fd);
        if (r3 < 0) {
            gpucc_kill_wedged_daemon(sock_path.c_str(), timeout_ms);
            _exit(124);
        }
        return 1;
    }
    ::close(fd);
    if (!out_s.empty()) gpucc_write_all_fd(STDOUT_FILENO, out_s.data(), out_s.size());
    if (!err_s.empty()) gpucc_write_all_fd(STDERR_FILENO, err_s.data(), err_s.size());
    _exit((int)(int32_t)rc_u);
}

int run_daemon_server(const std::string& sock_path) {
    signal(SIGPIPE, SIG_IGN);
    setenv("CUDA_MODULE_LOADING", "LAZY", 0);

    DaemonState daemon;
    daemon.init_once();

    std::string pid_path = sock_path + ".pid";
    ::unlink(sock_path.c_str());
    ::unlink(pid_path.c_str());
    int srv = ::socket(AF_UNIX, SOCK_STREAM, 0);
    if (srv < 0) { perror("gpucc --daemon socket"); return 1; }
    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    if (sock_path.size() >= sizeof(addr.sun_path)) {
        fprintf(stderr, "gpucc --daemon: socket path too long\n");
        ::close(srv);
        return 1;
    }
    memcpy(addr.sun_path, sock_path.c_str(), sock_path.size() + 1);
    if (::bind(srv, (struct sockaddr*)&addr, sizeof(addr)) != 0) {
        perror("gpucc --daemon bind");
        ::close(srv);
        return 1;
    }
    {
        int pfd = ::open(pid_path.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (pfd >= 0) {
            char pbuf[32];
            int plen = snprintf(pbuf, sizeof(pbuf), "%ld\n", (long)::getpid());
            if (plen > 0) gpucc_write_all_fd(pfd, pbuf, (size_t)plen);
            ::close(pfd);
        }
    }
    if (::listen(srv, 64) != 0) {
        perror("gpucc --daemon listen");
        ::close(srv);
        ::unlink(sock_path.c_str());
        ::unlink(pid_path.c_str());
        return 1;
    }

    int orig_out = ::dup(STDOUT_FILENO);
    int orig_err = ::dup(STDERR_FILENO);
    int mf_out = (int)::syscall(SYS_memfd_create, "gpucc_out", 0);
    int mf_err = (int)::syscall(SYS_memfd_create, "gpucc_err", 0);

    while (true) {
        int cfd = ::accept(srv, nullptr, nullptr);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            break;
        }
        uint32_t magic = 0, cmd = 0;
        if (!read_u32_fd(cfd, magic) || magic != GPUCC_DAEMON_MAGIC || !read_u32_fd(cfd, cmd)) {
            ::close(cfd);
            continue;
        }
        if (cmd == GPUCC_DCMD_STOP) {
            std::vector<uint8_t> resp;
            write_u32(resp, 0);
            write_str(resp, "");
            write_str(resp, "");
            gpucc_write_all_fd(cfd, resp.data(), resp.size());
            ::close(cfd);
            break;
        }
        if (cmd != GPUCC_DCMD_COMPILE) { ::close(cfd); continue; }

        std::string cwd;
        uint32_t nenv = 0, rargc = 0;
        if (!read_str_fd(cfd, cwd) || !read_u32_fd(cfd, nenv)) { ::close(cfd); continue; }
        std::vector<std::pair<std::string, std::string>> envs(nenv);
        bool ok = true;
        for (uint32_t i = 0; i < nenv && ok; i++) ok = read_str_fd(cfd, envs[i].first) && read_str_fd(cfd, envs[i].second);
        if (ok) ok = read_u32_fd(cfd, rargc);
        std::vector<std::string> args(rargc);
        for (uint32_t i = 0; i < rargc && ok; i++) ok = read_str_fd(cfd, args[i]);
        if (!ok) { ::close(cfd); continue; }

        // Apply client env & cwd
        for (size_t i = 0; i < GPUCC_DAEMON_ENV_KEY_COUNT; i++) ::unsetenv(GPUCC_DAEMON_ENV_KEYS[i]);
        for (const auto& kv : envs) ::setenv(kv.first.c_str(), kv.second.c_str(), 1);
        if (!cwd.empty()) { int cr = ::chdir(cwd.c_str()); (void)cr; }

        // Capture stdout & stderr into persistent zero-deadlock in-RAM memfds
        if (::ftruncate(mf_out, 0) != 0) {}
        ::lseek(mf_out, 0, SEEK_SET);
        if (::ftruncate(mf_err, 0) != 0) {}
        ::lseek(mf_err, 0, SEEK_SET);
        fflush(stdout); fflush(stderr);
        ::dup2(mf_out, STDOUT_FILENO);
        if (!getenv("GPUCC_DAEMON_DEBUG")) ::dup2(mf_err, STDERR_FILENO);

        std::vector<char*> cargv(rargc);
        for (uint32_t i = 0; i < rargc; i++) cargv[i] = &args[i][0];
        CliOpts opt;
        int rc = 1;
        if (!parse_cli_opts((int)rargc, cargv.data(), opt)) {
            print_usage(opt.show_help ? stdout : stderr);
            rc = opt.show_help ? 0 : 1;
        } else {
            rc = run_compile_and_link(opt, &daemon);
        }

        fflush(stdout); fflush(stderr);
        ::dup2(orig_out, STDOUT_FILENO);
        ::dup2(orig_err, STDERR_FILENO);

        auto read_memfd = [](int mfd) -> std::string {
            off_t sz = ::lseek(mfd, 0, SEEK_END);
            std::string s;
            if (sz > 0) {
                s.resize((size_t)sz);
                ::lseek(mfd, 0, SEEK_SET);
                gpucc_read_all_fd(mfd, &s[0], (size_t)sz);
            }
            return s;
        };
        std::string out_s = read_memfd(mf_out);
        std::string err_s = read_memfd(mf_err);

        cudaError_t cerr = cudaGetLastError();
        if (cerr == cudaSuccess) cerr = cudaDeviceSynchronize();
        bool fatal_cuda = (cerr != cudaSuccess);
        if (fatal_cuda) {
            char fbuf[256];
            snprintf(fbuf, sizeof(fbuf), "[GPUCC_DAEMON_FATAL] Sticky CUDA error (%s); recycling daemon\n",
                     cudaGetErrorString(cerr));
            err_s.append(fbuf);
            rc = 1;
        }

        std::vector<uint8_t> resp;
        resp.reserve(16 + out_s.size() + err_s.size());
        write_u32(resp, (uint32_t)(int32_t)rc);
        write_str(resp, out_s);
        write_str(resp, err_s);
        gpucc_write_all_fd(cfd, resp.data(), resp.size());
        ::close(cfd);

        if (fatal_cuda) {
            ::close(srv);
            ::unlink(sock_path.c_str());
            ::unlink(pid_path.c_str());
            _exit(1);
        }
    }

    ::close(srv);
    ::unlink(sock_path.c_str());
    ::unlink(pid_path.c_str());
    gpucc_unlink_daemon_lock(sock_path.c_str());
    _exit(0);
}
