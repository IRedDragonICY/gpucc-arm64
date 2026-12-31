#pragma once
#include <string>

std::string default_daemon_sock();
int run_daemon_client(int argc, char** argv, const std::string& sock_path, bool stop_cmd);
int run_daemon_server(const std::string& sock_path);
