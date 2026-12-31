#pragma once
#include <string>
#include <vector>

int run_host_linker(
    const std::vector<std::string>& objs,
    const std::vector<std::string>& link_inputs,
    const std::string& exe_out,
    const std::vector<std::string>& link_flags);
