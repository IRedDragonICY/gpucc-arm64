unsigned char big_bss_mid[262144];
extern int fn_lo(int x);
extern int fn_hi(int x);

int fn_mid(int x) {
    big_bss_mid[1000] = (unsigned char)x;
    big_bss_mid[200000] = (unsigned char)(x + 5);
    return fn_lo(x) + fn_hi(x) + (int)big_bss_mid[1000] + (int)big_bss_mid[200000];
}
