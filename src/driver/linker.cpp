#include "driver/linker.hpp"
#include <cstdio>
#include <sys/wait.h>
#include <unistd.h>

int run_host_linker(
    const std::vector<std::string>& objs,
    const std::vector<std::string>& link_inputs,
    const std::string& exe_out,
    const std::vector<std::string>& link_flags)
{
    std::vector<std::string> args = { "cc" };
    args.reserve(objs.size() + link_inputs.size() + link_flags.size() + 4);
    for (const auto& o : objs) args.push_back(o);
    for (const auto& li : link_inputs) args.push_back(li);
    args.push_back("-o");
    args.push_back(exe_out);
    for (const auto& lf : link_flags) args.push_back(lf);

    std::vector<char*> argv_c;
    argv_c.reserve(args.size() + 1);
    for (auto& s : args) argv_c.push_back(&s[0]);
    argv_c.push_back(nullptr);

    pid_t pid = ::fork();
    if (pid == 0) {
        ::execvp("cc", argv_c.data());
        perror("gpucc: failed to invoke linker (cc)");
        _exit(127);
    }
    if (pid > 0) {
        int status = 0;
        ::waitpid(pid, &status, 0);
        return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
    }
    perror("gpucc: fork failed");
    return 1;
}
