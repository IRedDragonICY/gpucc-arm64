const unsigned char big_rodata_lo[131072] = {
    [0] = 11,
    [65536] = 22,
    [131071] = 33
};

int fn_lo(int x) {
    return x + (int)big_rodata_lo[0] + (int)big_rodata_lo[65536] + (int)big_rodata_lo[131071];
}
