#include "reg.h"
const struct RegEntry reg_entry_1 __attribute__((section("my_reg_tab"), used, aligned(8))) = { 1, 100 };
