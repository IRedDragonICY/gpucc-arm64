extern int fn_mid(int x);
extern unsigned char big_bss_mid[262144];

int main(void) {
    if (big_bss_mid[0] != 0 || big_bss_mid[262143] != 0) return 1;
    /* fn_lo(4) = 4 + 11 + 22 + 33 = 70
       fn_hi(4) = 8 + 5 + 7 = 20
       mid bss = 4 + 9 = 13
       total = 103 */
    int r = fn_mid(4);
    if (r != 103) return 2;
    return 0;
}
