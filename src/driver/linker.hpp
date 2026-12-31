#pragma once
#include "driver/gpu_link_bridge.hpp"
#include <string>
#include <vector>

int run_host_linker(
    const std::vector<std::string>& objs,
    const std::vector<std::string>& link_inputs,
    const std::string& exe_out,
    const std::vector<std::string>& link_flags);

int run_host_linker_argv(const std::vector<std::string>& args);
