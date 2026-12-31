#include "fs_exit.h"

extern char _stext[], _etext[], _srodata[], _sdata[], _edata[], __bss_start[], _end[];
extern int check_data(void);

void custom_entry(void) {
    uintptr_t st = (uintptr_t)_stext;
    uintptr_t et = (uintptr_t)_etext;
    uintptr_t sr = (uintptr_t)_srodata;
    uintptr_t sd = (uintptr_t)_sdata;
    uintptr_t ed = (uintptr_t)_edata;
    uintptr_t bs = (uintptr_t)__bss_start;
    uintptr_t en = (uintptr_t)_end;

    if (st < 0x400000UL) fs_exit(10);
    if (!(st < et && et <= sr && sr <= sd && sd <= ed && ed <= bs && bs < en)) fs_exit(11);
    if ((sr % 4096UL) != 0) fs_exit(12);
    if ((sd % 4096UL) != 0) fs_exit(13);
    if ((bs % 16UL) != 0) fs_exit(14);
    int rc = check_data();
    fs_exit(rc);
}
