#ifndef _GPUCC_UCHAR_H
#define _GPUCC_UCHAR_H

#include_next <uchar.h>

#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 202311L
#ifndef __char8_t_defined
#define __char8_t_defined 1
typedef unsigned char char8_t;
#endif
#endif

#endif
