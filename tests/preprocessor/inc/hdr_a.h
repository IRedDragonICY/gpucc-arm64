/* Local header with relative include of sibling header */
#ifndef GPUCC_PP_HDR_A_H
#define GPUCC_PP_HDR_A_H
#include "hdr_b.h"
#define HDR_A_VAL (HDR_B_VAL + 42)
#endif
