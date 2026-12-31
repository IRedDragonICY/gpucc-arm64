const int ro_magic = 0x11223344;
int rw_magic = 0x55667788;
int bss_arr[64];

int check_data(void) {
    if (ro_magic != 0x11223344) return 1;
    if (rw_magic != 0x55667788) return 2;
    for (int i = 0; i < 64; i++) {
        if (bss_arr[i] != 0) return 3;
    }
    bss_arr[31] = 99;
    return bss_arr[31] == 99 ? 0 : 4;
}
