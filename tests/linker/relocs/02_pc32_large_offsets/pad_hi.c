const unsigned char big_rodata_hi[131072] = {
    [0] = 5,
    [131071] = 7
};

int fn_hi(int x) {
    return x * 2 + (int)big_rodata_hi[0] + (int)big_rodata_hi[131071];
}
