#pragma once
#include "driver/cli.hpp"

struct DaemonState;

int run_compile(const CliOpts& opt, DaemonState* daemon);
int run_compile_and_link(const CliOpts& opt, DaemonState* daemon);
