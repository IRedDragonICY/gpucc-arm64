#include "reg.h"
const struct RegEntry reg_entry_2 __attribute__((section("my_reg_tab"), used, aligned(8))) = { 2, 200 };
