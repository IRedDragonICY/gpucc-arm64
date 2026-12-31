/*
 * Csmith Reduced Regression Reproducer
 * Seed:              104 (c99-core: --seed 104 --no-packed-struct)
 * Failure Category:  RUN_CRASH (original: SIGSEGV rc=-11; reduced: corrupted exit code rc=20)
 * Reduction:         cvise 4-gate (strict C99 + Clang UBSan/ASan pattern-init + GCC zero-init)
 *                    67,657 B / 1,014 lines -> 25,167 B / 322 lines (62.8% reduction)
 * Expected (Clang/GCC): rc=0,  stdout="checksum = FFFFFFFF"
 * Actual   (gpucc):     rc=20, stdout="checksum = FFFFFFFF"
 */
#include "csmith.h"
 struct S0 {
       volatile unsigned f0 : 2;
    };
     static uint16_t g_13 = 7UL;
     static int64_t g_46 = 0L;
     static int32_t g_48 = 0L;
     static volatile int64_t g_50[8][8][4] = {
   {
  {
 0xD8D58945CB296AD9LL,0L,0xD8D58945CB296AD9LL,0x1A76A447D0519924LL}
  }
   };
     static uint8_t g_52 = 0xBBL;
     static int32_t *g_57[4] = {
   &g_48,&g_48,&g_48,&g_48};
     static int32_t ** volatile g_59 = &g_57[0];
     static int8_t g_96 = (-3L);
     static int16_t g_113 = 0xFE07L;
     static struct S0 g_141 = {
   1};
     static int8_t g_194[9] = {
   (-3L),0x70L,0x70L,(-3L),0x70L,0x70L,(-3L),0x70L,0x70L};
     static uint8_t g_206 = 0x5BL;
     static uint8_t g_227 = 0x05L;
     static uint16_t g_270 = 4UL;
     static volatile struct S0 g_330[2][3][7] = {
   {
  {
 {
1}
 }
  }
   };
     static struct S0 g_333[2][8][10] = {
   {
  {
 {
1}
 }
  }
   };
     static struct S0 *g_332 = &g_333[1][5][9];
     static uint32_t g_345[9] = {
   0UL,0UL,0UL,0UL,0UL,0UL,0UL,0UL,0UL};
     static struct S0 ** volatile g_349 = &g_332;
     static uint64_t g_355 = 0UL;
     static int32_t *g_359 = &g_48;
     static int32_t ** volatile g_358 = &g_359;
     static uint32_t *g_371 = (void*)0;
     static volatile uint64_t *g_457 = (void*)0;
     static uint64_t g_459 = 18446744073709551606UL;
     static uint64_t *g_458 = &g_459;
     static volatile int64_t *g_500 = &g_50[0][6][2];
     static struct S0 ** volatile *g_600 = &g_349;
     static int16_t g_625[10][6][4] = {
   {
  {
 0xAD5BL,0x4C53L,(-3L),0xCB4EL}
  }
   };
     static struct S0 g_690[10] = {
   {
  0}
   };
     static struct S0 **g_694 = &g_332;
     static struct S0 ***g_693 = &g_694;
     static struct S0 g_698 = {
   1};
     static volatile int16_t * volatile *g_710 = (void*)0;
     static struct S0 g_715 = {
   0};
     static struct S0 g_732 = {
   0};
     static uint8_t g_749 = 1UL;
     static uint8_t *g_748 = &g_749;
     static int32_t ** const  volatile g_805 = &g_57[3];
     static struct S0 g_831[10][6][2] = {
   {
  {
 {
0}
 }
  }
   };
     static volatile struct S0 g_834 = {
   1};
     static int16_t *g_848 = (void*)0;
     static struct S0 g_861[8][2] = {
   {
  {
 1}
  }
   };
     static int32_t ** volatile g_879 = &g_57[3];
     static int32_t ** const  volatile g_946 = &g_359;
     static int64_t g_949 = (-1L);
     static struct S0 g_992[5] = {
   {
  0}
   };
     static volatile struct S0 g_1004[6] = {
   {
  0}
   };
     static uint32_t g_1021 = 0x2560B948L;
     static struct S0  func_60(int32_t * p_61, uint8_t  p_62, int32_t * p_63);
     static int32_t * func_64(int32_t  p_65, uint16_t  p_66, const int64_t * p_67, int32_t * const  p_68);
     static uint8_t  func_2(uint32_t  p_3, int32_t  p_4, uint32_t  p_5, int8_t  p_6, int64_t  p_7) {
         int16_t l_753 = 0xD967L;
        int32_t *l_778 = &g_48;
        int32_t l_829 = 0xA206D675L;
        uint32_t l_874 = 9UL;
        uint32_t *l_906[9] = {
  &g_345[3],&l_874,&g_345[3],&l_874,&g_345[3],&l_874,&g_345[3],&l_874,&g_345[3]};
        uint8_t *l_943 = &g_749;
        int16_t *** const l_1002 = (void*)0;
        for (p_6 = 8;
    (p_6 >= 2);
    p_6 -= 1)     {
            int64_t l_762 = 0L;
           uint16_t * const l_776 = &g_13;
           int32_t *l_796[5];
           int32_t *l_804 = &g_48;
           struct S0 *l_830 = &g_831[7][4][0];
           int16_t **l_986 = &g_848;
           int i;
           for (i = 0;
   i < 5;
   i++)             l_796[i] = &g_48;
           for (p_7 = 8;
   (p_7 >= 1);
   p_7 -= 1)         {
               int32_t l_754[8] = {
(-6L),(-6L),(-6L),(-6L),(-6L),(-6L),(-6L),(-6L)};
              uint16_t l_770 = 0x7333L;
              uint64_t **l_821 = &g_458;
              int32_t l_1006[9][6] = {
{(-1L),1L,0x822F22DEL,(-2L),0L,0x8CF42841L}
,{(-2L),0xDC941F67L,(-1L),0x8CF42841L,0xFC01BB45L,0x6EBCE2B3L}
,{(-2L),(-7L),(-2L),(-2L),(-7L),(-2L)}
,{(-1L),0L,0xD95DE759L,(-2L),0x00511103L,(-3L)}
,{(-2L),(-2L),8L,0x8CF42841L,0xDC941F67L,0x822F22DEL}
,{(-2L),2L,0x8CF42841L,(-2L),2L,(-1L)}
,{(-1L),0x00511103L,0x6EBCE2B3L,(-2L),1L,(-2L)}
,{(-2L),0xFC01BB45L,(-2L),0x8CF42841L,(-2L),0xD95DE759L}
,{(-2L),4L,(-3L),(-2L),4L,0xD121F132L}
};
              int32_t l_1022[8] = {
(-1L),0x839DD584L,(-1L),0x839DD584L,(-1L),0x839DD584L,(-1L),0x839DD584L};
              for (g_206 = 0;
  (g_206 == 3);
  g_206 = safe_add_func_int8_t_s_s(g_206, 1))             {
                  int32_t **l_809 = (void*)0;
                 int32_t ***l_808 = &l_809;
                 int32_t ***l_810 = (void*)0;
                 int32_t **l_812[6][8] = {{&l_778,(void*)0,(void*)0,&g_57[3],&g_359,&l_778,(void*)0,&l_796[3]},{&g_57[0],&l_804,&l_778,&g_359,&g_359,&l_778,&l_804,&g_57[0]},{&l_778,&g_57[0],&l_804,&l_796[3],(void*)0,&l_804,(void*)0,&l_778},{&l_804,&l_804,&l_796[4],&l_804,&l_796[3],&l_804,&l_796[4],&l_804},{&l_778,&g_57[0],&l_778,&l_804,&l_778,&l_778,(void*)0,&l_796[4]},{&l_804,&l_804,&g_359,(void*)0,&l_778,&l_778,(void*)0,&g_359}};
                 int32_t ***l_811 = &l_812[0][6];
                 int16_t *l_820 = &l_753;
                 int16_t **l_819 = &l_820;
                 int16_t *** const l_818 = &l_819;
                 uint64_t ***l_822 = &l_821;
                 uint64_t **l_824[4][5][3] = {{{&g_458,&g_458,&g_458},{(void*)0,&g_458,&g_458},{&g_458,&g_458,&g_458},{&g_458,&g_458,(void*)0},{&g_458,&g_458,&g_458}},{{(void*)0,&g_458,&g_458},{&g_458,&g_458,&g_458},{&g_458,&g_458,(void*)0},{&g_458,&g_458,&g_458},{&g_458,(void*)0,&g_458}},{{&g_458,&g_458,&g_458},{(void*)0,&g_458,&g_458},{&g_458,&g_458,&g_458},{&g_458,&g_458,&g_458},{&g_458,&g_458,&g_458}},{{(void*)0,&g_458,(void*)0},{&g_458,&g_458,&g_458},{&g_458,&g_458,&g_458},{&g_458,&g_458,&g_458},{&g_458,&g_458,(void*)0}}};
                 uint64_t ***l_823 = &l_824[1][1][0];
                 int i, j, k;
                 if (p_6)                     break;
                 (*g_805) = l_804;
                 (*g_359) = (safe_rshift_func_uint16_t_u_s(((((*l_811) = ((*l_808) = &g_57[3])) != ((((~(safe_add_func_int32_t_s_s((safe_sub_func_uint8_t_u_u((l_818 == &g_710), (((*l_822) = l_821) == ((*l_823) = &g_458)))), ((((((255UL | (((*g_748) = (*g_748)) & (safe_mul_func_int16_t_s_s((safe_mod_func_uint8_t_u_u((g_732.f0 & (&g_48 != &g_48)), l_829)), p_7)))) , (void*)0) != l_830) == (*l_804)) || 0xA63BL) ^ g_13)))) <= l_754[2]) >= 0x74L) , &l_778)) | 0xD4L), p_4));
                 (*g_59) = &l_829;
             }
              for (g_270 = 0;
  (g_270 < 17);
  g_270++)             {
                  int16_t l_835 = 5L;
                 int16_t *l_847 = &g_625[7][2][2];
                 int32_t l_853 = 0x9D409D17L;
                 (**g_694) = g_834;
                 if (((*g_359) = (p_6 & l_835)))                 {                      uint8_t l_854 = 0x86L;                     (*l_830) = (**g_349);                     l_854 ^= ((*l_778) = (&p_5 != &p_5));                 }
                 else                 {                      uint64_t l_857 = 0UL;                     for (l_835 = (-4); (l_835 < 9); l_835++)                     {                          int32_t *l_860 = &l_829;                         ++l_857;                         g_861[1][0] = func_60(&l_829, (*g_748), l_860);                     }                 }
                 (*l_778) &= 9L;
             }
              for (l_762 = 0;
  (l_762 >= (-13));
  --l_762)             {
                  uint32_t l_866 = 4294967287UL;
                 int32_t l_873[6] = {3L,3L,3L,3L,3L,3L};
                 struct S0 ****l_886 = &g_693;
                 int32_t *l_981 = &l_754[5];
                 int16_t ***l_987 = &l_986;
                 uint64_t *l_989 = &g_355;
                 int16_t l_1031 = 0x7B23L;
                 int i;
                 for (g_113 = (-27);
 (g_113 <= 12);
 ++g_113)                 {                      l_866 |= ((*l_778) = 7L);                     (*g_359) |= 0x31700187L;                 }
                 for (p_5 = 17;
 (p_5 == 24);
 p_5 = safe_add_func_uint64_t_u_u(p_5, 2))                 {                      int16_t l_869[3];                     int32_t l_871[5][7] = {{0xD90F5B59L,2L,0xD90F5B59L,2L,0xD90F5B59L,2L,0xD90F5B59L},{0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL},{0xD90F5B59L,2L,0xD90F5B59L,2L,0xD90F5B59L,2L,0xD90F5B59L},{0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL,0xBD6E9A8DL},{0xD90F5B59L,2L,0xD90F5B59L,2L,0xD90F5B59L,2L,0xD90F5B59L}};                     uint16_t *l_896 = (void*)0;                     int8_t l_923 = 0xA2L;                     int i, j;                     for (i = 0; i < 3; i++)                         l_869[i] = (-5L);                     --l_874;                     for (g_96 = 0; (g_96 <= 5); g_96++)                     {                          int16_t l_880 = (-2L);                         struct S0 **l_881 = (void*)0;                         uint8_t *l_895 = &g_52;                         int64_t *l_897 = &g_46;                         int32_t *l_898 = (void*)0;                         int32_t **l_899[10][9][2] = {{{&g_57[3],&l_898},{&l_898,(void*)0},{&l_898,&g_57[3]},{(void*)0,&l_804},{&g_57[3],&g_57[3]},{&l_796[0],&l_796[1]},{&g_57[3],&l_796[0]},{(void*)0,&l_898},{&l_898,&l_796[0]}},{{&g_57[3],&l_898},{&l_796[0],&g_57[3]},{(void*)0,(void*)0},{(void*)0,&l_898},{&g_57[3],(void*)0},{&l_796[0],&l_778},{&g_57[3],&g_57[0]},{&g_57[3],&l_804},{&l_796[1],&g_57[3]}},{{&g_57[0],&l_804},{&l_778,(void*)0},{&g_57[0],(void*)0},{&l_796[2],&g_57[3]},{&g_57[2],&g_57[3]},{&l_796[2],(void*)0},{&g_57[0],(void*)0},{&l_778,&l_804},{&g_57[0],&g_57[3]}},{{&l_796[1],&l_804},{&g_57[3],&g_57[0]},{&g_57[3],&l_778},{&l_796[0],(void*)0},{&g_57[3],&l_898},{(void*)0,(void*)0},{(void*)0,&g_57[3]},{&l_796[0],&l_898},{&g_57[3],&l_796[0]}},{{&l_898,&l_898},{(void*)0,&l_796[0]},{&g_57[3],&l_796[1]},{&l_796[0],&g_57[3]},{&g_57[3],&l_804},{(void*)0,&g_57[3]},{&l_898,(void*)0},{&l_898,&l_898},{&g_57[3],(void*)0}},{{&g_57[3],&l_804},{&g_57[1],&l_778},{&g_57[0],(void*)0},{&l_796[4],(void*)0},{(void*)0,&l_898},{&l_796[2],&l_796[0]},{&g_359,&g_57[3]},{&l_898,&l_898},{&g_57[0],&l_778}},{{&l_796[4],&l_804},{(void*)0,&l_778},{&l_796[1],&g_57[3]},{&g_57[3],&g_57[0]},{&l_796[0],&l_898},{&l_796[0],&g_57[3]},{&l_898,&l_898},{(void*)0,&l_804},{(void*)0,&g_57[3]}},{{&l_796[0],&l_898},{&l_796[0],&l_796[0]},{&l_898,&l_796[0]},{&l_898,&l_796[0]},{&l_796[0],&l_898},{&l_796[0],&g_57[3]},{(void*)0,&l_804},{(void*)0,&l_898},{&l_898,&g_57[3]}},{{&l_796[0],&l_898},{&l_796[0],&g_57[0]},{&g_57[3],&g_57[3]},{&l_796[1],&l_778},{(void*)0,&l_804},{&l_796[4],&l_778},{&g_57[0],&l_898},{&l_898,&g_57[3]},{&g_359,&l_796[0]}},{{&l_778,&l_778},{(void*)0,(void*)0},{&g_57[3],&g_57[1]},{&g_57[3],&g_57[3]},{&l_804,&g_359},{(void*)0,(void*)0},{(void*)0,(void*)0},{&g_57[1],&l_898},{&l_796[0],&g_57[0]}}};                         int i, j, k;                         (*g_879) = &l_873[5];                         (*g_358) = l_898;                         return (*g_748);                     }                     if ((safe_mod_func_uint16_t_u_u((safe_div_func_int64_t_s_s((((safe_sub_func_uint8_t_u_u(((void*)0 != &l_830), 0xECL)) <= (l_906[6] != &l_874)) < p_3), (safe_rshift_func_int16_t_s_s((+(safe_div_func_uint8_t_u_u(0UL, ((safe_div_func_uint64_t_u_u(((0x65L & 1UL) , p_3), l_754[5])) , 1L)))), 7)))), 0xD796L)))                     {                          int64_t *l_921 = (void*)0;                         int64_t *l_922 = &g_46;                         int32_t l_924 = 0xAE0195E1L;                         int8_t *l_925 = &g_96;                         uint8_t l_926 = 0x65L;                         uint64_t *l_927 = &g_355;                         l_873[5] &= ((((*l_776) = (((*g_748) != (*g_748)) < (l_866 != p_6))) & 0xBDD1L) , ((safe_add_func_int64_t_s_s(0L, (p_4 ^ (((*l_927) = (safe_sub_func_uint64_t_u_u((safe_mul_func_int8_t_s_s(((*l_925) = ((9UL ^ ((((*l_922) = ((+(&p_6 == &g_194[6])) == (-1L))) && l_923) , (*g_371))) == l_924)), 0xFCL)), l_926))) || p_4)))) || l_754[5]));                         (*l_778) = (+((*l_927) = (g_227 || (p_4 != ((((safe_add_func_int8_t_s_s((safe_rshift_func_int16_t_s_u((safe_div_func_uint64_t_u_u((safe_add_func_int16_t_s_s((((*l_778) & (g_625[7][2][2] = (safe_rshift_func_int16_t_s_u((l_923 >= ((safe_mod_func_int64_t_s_s(((*g_500) && l_866), ((safe_div_func_int32_t_s_s(((void*)0 == l_943), (((*g_748)++) , (*g_359)))) , p_4))) < 7L)), 6)))) || (*g_748)), g_96)), l_754[5])), l_873[5])), p_4)) & 8UL) , (void*)0) == (void*)0)))));                         return p_7;                     }                     else                     {                          if (p_6)                             break;                         (*g_946) = l_796[0];                         (***g_600) = (((safe_lshift_func_uint16_t_u_u(l_873[5], 13)) || (l_754[1] < (((*l_804) = g_949) <= ((safe_mod_func_uint32_t_u_u((((*l_943)--) <= (safe_unary_minus_func_uint8_t_u((safe_mul_func_uint16_t_u_u((safe_sub_func_uint16_t_u_u(p_4, (((safe_add_func_uint16_t_u_u(l_770, g_206)) < ((safe_lshift_func_int8_t_s_u(p_6, 5)) | (l_754[7] & ((safe_lshift_func_uint8_t_u_u(0UL, 2)) | (*g_371))))) | l_873[5]))), g_46))))), p_3)) | g_330[1][2][6].f0)))) , (*l_830));                     }                     for (g_48 = 1; (g_48 >= 0); g_48 -= 1)                     {                          uint8_t *l_980 = &g_227;                         int i, j, k;                         l_981 = &l_871[(g_48 + 1)][(g_48 + 1)];                         if ((*l_804))                             break;                         l_871[(g_48 + 1)][(g_48 + 1)] = (*l_981);                     }                 }
                 if ((safe_sub_func_int64_t_s_s(0xF78454E4F56310CDLL, ((0x0973BF7CL < (((*g_371) ^= ((void*)0 == &g_345[2])) , ((++(*l_776)) > 65533UL))) ^ ((((*l_987) = l_986) == &g_848) < ((~((*l_989) = ((void*)0 == &g_710))) , p_4))))))                 {                      if (p_7)                         break;                 }
                 else                 {                      int16_t *** const l_1001 = &l_986;                     struct S0 ****l_1017 = &g_693;                     uint32_t *l_1020 = &g_1021;                     int32_t l_1026 = 1L;                     int32_t l_1027 = 1L;                     int32_t l_1029 = 0xF2AFA059L;                     int32_t l_1032 = 0x288A1110L;                     int32_t l_1034 = 0x559A7105L;                     int32_t l_1035 = 0xCEB54692L;                     int32_t l_1036 = 0xBE4F326CL;                     int32_t l_1038 = 7L;                     int32_t l_1039 = 0L;                     for (g_13 = 5; (g_13 == 17); g_13 = safe_add_func_int16_t_s_s(g_13, 2))                     {                          const int8_t l_1003 = 0x29L;                         uint8_t *l_1005[7];                         int i;                         for (i = 0; i < 7; i++)                             l_1005[i] = &g_227;                         l_1006[3][4] &= (1L > (l_754[7] ^= (g_992[3] , ((++(*l_943)) | (safe_mod_func_int64_t_s_s((((((((p_3 & ((((((safe_sub_func_uint32_t_u_u((((0UL > (l_1001 != l_1002)) != 0x02D8L) >= (0x32L ^ (0xE7E145F2L == l_770))), 0x7129EB42L)) , l_1003) & p_7) & p_4) ^ 0x108E341E7C686A9DLL) && 0x4CAE27CBB380B9EELL)) | 0L) || 9L) || p_4) , g_1004[3]) , (*g_371)) , (*l_778)), 0xE0657A444FA7768CLL))))));                     }                     for (l_874 = 0; (l_874 <= 8); l_874 += 1)                     {                          int32_t l_1019 = 1L;                         int32_t l_1023 = (-4L);                         int32_t l_1024 = 9L;                         int32_t l_1025 = (-1L);                         int32_t l_1030 = 0x2439C239L;                         int32_t l_1033[6][10][4] = {{{0x321CBBD8L,1L,9L,0L},{0x0176E78CL,1L,0xA858C3BEL,(-10L)},{0x4B5CED3EL,(-6L),(-1L),5L},{0xBA36D0FFL,1L,0xD3223711L,0x71DE9406L},{0x1AB326EFL,(-1L),1L,(-1L)},{0x92A61B4BL,1L,(-6L),0x5206519EL},{0x5F85BED5L,1L,0L,7L},{0xD1AC7F33L,(-9L),0x5EFB5242L,0x298D824EL},{(-1L),0x5EFB5242L,0xF4CEA00DL,(-10L)},{7L,(-10L),0xF9779B56L,0xF7FED957L}},{{(-9L),7L,0x7DC78392L,0x72997034L},{1L,(-10L),0x6C3D27E4L,(-8L)},{0xFCC82B54L,5L,0xFCC82B54L,(-1L)},{0x440E2ECBL,(-2L),0x5206519EL,0x0B17006DL},{0x406D630AL,(-1L),0x92A61B4BL,(-2L)},{(-1L),(-1L),0x92A61B4BL,0xD762D04DL},{0x406D630AL,0x6C3D27E4L,0x5206519EL,(-5L)},{0x440E2ECBL,0xBA48A9AAL,0xFCC82B54L,0x1AB326EFL},{0xFCC82B54L,0x1AB326EFL,0x6C3D27E4L,(-6L)},{1L,1L,0x7DC78392L,7L}},{{(-9L),5L,0xF9779B56L,0x406D630AL},{7L,0x440E2ECBL,0xF4CEA00DL,(-1L)},{(-1L),(-5L),0x5EFB5242L,0xDD432855L},{0xD1AC7F33L,0xF9779B56L,0L,(-6L)},{0x5F85BED5L,0x0176E78CL,(-6L),0xEA8BB80DL},{0x92A61B4BL,(-1L),1L,4L},{0x1AB326EFL,0x59B9D548L,0xD3223711L,0xFCC82B54L},{0xBA36D0FFL,0x0B17006DL,(-1L),0x2B3A1577L},{0x4B5CED3EL,0L,0xA858C3BEL,1L},{0x0176E78CL,0x90370124L,9L,(-1L)}},{{0x321CBBD8L,7L,(-1L),0xB506D0AAL},{(-1L),4L,0x5F85BED5L,1L},{(-10L),7L,0x0B17006DL,0x6D66ABA1L},{0xF9779B56L,(-10L),(-10L),1L},{(-1L),(-6L),0L,0xBA48A9AAL},{2L,(-6L),4L,0x5EFB5242L},{0xB33AAFDFL,1L,1L,0xB33AAFDFL},{(-1L),0x4B5CED3EL,0x1AB326EFL,(-1L)},{0xF7FED957L,0x298D824EL,(-1L),0xBA36D0FFL},{(-5L),(-5L),5L,0xBA36D0FFL}},{{0x59B9D548L,0x298D824EL,0x90370124L,(-1L)},{2L,0x4B5CED3EL,1L,0xB33AAFDFL},{0xD64BF14CL,1L,1L,0x5EFB5242L},{1L,0x92A61B4BL,0x8DE9563DL,0x72997034L},{0x5F85BED5L,2L,1L,(-6L)},{0x59B9D548L,0x7DC78392L,(-10L),1L},{(-10L),7L,5L,0xB506D0AAL},{(-1L),7L,1L,0xD3223711L},{0xD3223711L,(-5L),0L,0x40729215L},{1L,0xA7BD4C4EL,0xF4CEA00DL,(-10L)}},{{1L,0x15E7BA6AL,0x0B17006DL,0x406D630AL},{7L,0x0E0F8A24L,1L,(-9L)},{(-8L),0x5EFB5242L,0xBA48A9AAL,7L},{0x5206519EL,0xB4320713L,0x71DE9406L,(-6L)},{0x2B3A1577L,0x0B17006DL,(-8L),2L},{0xD1AC7F33L,(-1L),0x3326A0C4L,0xF7FED957L},{0xB5B50B64L,0x2B3A1577L,0L,0x61C4EC02L},{0x0E0F8A24L,7L,(-6L),0xD762D04DL},{0xB506D0AAL,1L,(-5L),0x8DE9563DL},{2L,(-1L),0x5EFB5242L,(-10L)}}};                         uint32_t l_1040[1];                         int i, j, k;                         for (i = 0; i < 1; i++)                             l_1040[i] = 4294967288UL;                         l_1022[3] ^= ((((safe_rshift_func_uint16_t_u_s(((g_194[p_7] = (safe_sub_func_uint32_t_u_u((g_194[p_6] , (&g_57[3] == (void*)0)), g_194[p_6]))) , (safe_rshift_func_int8_t_s_s(l_754[5], 0))), 8)) ^ ((safe_mul_func_uint16_t_u_u((((((safe_add_func_int16_t_s_s(((((&g_600 == l_1017) , l_1006[8][0]) , ((~(((*l_778) = ((((p_6 > p_7) <= l_770) , 0xD4B3E03DL) , (*g_359))) > 0x953A4273L)) <= p_3)) || p_4), 0x28F7L)) < 0xF1EB5897L) || p_7) > g_459) | p_7), l_1019)) <= p_6)) , l_1020) != &p_5);                         if (g_194[p_7])                             break;                         ++l_1040[0];                     }                     if ((*l_804))                         break;                 }
             }
          }
       }
        return (*g_748);
    }
     static uint32_t  func_8(uint32_t  p_9, uint32_t  p_10, uint32_t  p_11, uint8_t  p_12) {
         uint32_t l_29[10][5] = {
  {
 0x63EC58F5L,0x9333C7D2L,0x4856CD83L,18446744073709551615UL,0x28033590L}
  };
        int64_t l_361 = 0x5BEBF575A85F3DA2LL;
        int8_t l_401[5][3][5] = {
  {
 {
1L,5L,0L,5L,1L}
 }
  };
        int32_t l_411[5][8] = {
  {
 0x0DBD586CL,0x0DBD586CL,4L,0x2ECA8752L,3L,(-5L),0x5287D1BFL,0L}
  };
        uint64_t l_412 = 18446744073709551612UL;
        int8_t *l_443 = &l_401[0][0][3];
        uint8_t l_479 = 4UL;
        for (g_13 = 0;
    (g_13 <= 13);
    g_13 = safe_add_func_uint8_t_u_u(g_13, 4))     {
       }
        if ((safe_lshift_func_uint16_t_u_s((safe_mul_func_int8_t_s_s((p_11 < p_12), (safe_lshift_func_int8_t_s_u((safe_div_func_uint64_t_u_u((((((0x2959L && l_412) , (g_355 ^= (safe_mod_func_uint8_t_u_u(g_270, ((*l_443) = (safe_lshift_func_int8_t_s_u((safe_lshift_func_int8_t_s_s((safe_sub_func_int32_t_s_s((((safe_add_func_int8_t_s_s(l_401[4][1][1], (safe_mod_func_uint8_t_u_u((safe_rshift_func_int8_t_s_s((!(((*g_359) = l_411[4][0]) & l_411[1][7])), (safe_mod_func_int16_t_s_s((safe_lshift_func_int16_t_s_s(((l_411[3][0] != p_9) == g_50[5][3][3]), g_345[3])), 6L)))), g_52)))) , g_194[1]) && p_9), p_12)), 5)), 1))))))) != p_10) , g_345[4]) || (-1L)), g_345[3])), 5)))), 8)))     {
            int32_t l_449 = 0x4D798EFAL;
           if (p_9)         {
               uint32_t l_465 = 0xF29B88CEL;
              for (g_13 = (-19);
  (g_13 == 37);
  g_13 = safe_add_func_int64_t_s_s(g_13, 3))             {
                  uint64_t l_450 = 0x1ADC250C173B5D6ALL;
                 int32_t *l_467[1][9] = {{&l_411[1][3],&l_411[0][1],&l_411[0][1],&l_411[1][3],&l_411[0][1],&l_411[0][1],&l_411[1][3],&l_411[0][1],&l_411[0][1]}};
                 int i, j;
                 for (l_361 = (-3);
 (l_361 >= 2);
 ++l_361)                 {                      int16_t *l_456[1];                     int32_t l_460 = (-9L);                     const int64_t *l_466 = &l_361;                     int i;                     for (i = 0; i < 1; i++)                         l_456[i] = &g_113;                     --l_450;                     if (l_450)                         break;                     l_467[0][6] = func_64((((g_355 = l_411[4][0]) | (safe_sub_func_int16_t_s_s((+g_330[1][2][6].f0), ((l_460 |= (((g_113 |= p_12) , g_457) != (g_458 = &l_450))) , ((safe_rshift_func_int8_t_s_s(l_29[8][3], 4)) || (*g_371)))))) , p_10), ((safe_add_func_int16_t_s_s((p_12 & 0L), l_465)) > (*g_371)), l_466, &g_48);                 }
             }
              for (g_46 = 1;
  (g_46 >= 0);
  g_46 -= 1)             {
                  return l_449;
             }
               int32_t **l_493 = &g_57[3];
              for (l_449 = 0;
  (l_449 < 9);
  l_449++)             {
                  int64_t l_470 = 1L;
                 int32_t *l_471 = &l_411[1][4];
                 int32_t *l_472[10][2][10] = {{{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48},{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48}},{{&g_48,&g_48,(void*)0,&g_48,&g_48,(void*)0,&g_48,&g_48,(void*)0,&g_48},{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48}},{{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48},{&g_48,&g_48,(void*)0,&g_48,&g_48,(void*)0,&g_48,&g_48,(void*)0,&g_48}},{{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48},{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48}},{{&g_48,&g_48,(void*)0,&g_48,&g_48,(void*)0,&g_48,&g_48,(void*)0,&g_48},{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48}},{{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,(void*)0},{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48}},{{&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48},{(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0}},{{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48},{&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48}},{{(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0},{&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48,&g_48}},{{&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48},{(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0,&g_48,(void*)0,(void*)0}}};
                 uint8_t l_473 = 1UL;
                 int i, j, k;
                 if (l_449)                     break;
                 ++l_473;
                 (*l_471) |= l_401[0][0][3];
             }
          }
       }
        return (*g_371);
    }
     static struct S0  func_15(int32_t  p_16, uint32_t  p_17, uint32_t  p_18, const uint32_t  p_19, uint32_t  p_20) {
        return (*g_332);
    }
     static uint32_t  func_21(int64_t  p_22, uint32_t  p_23, const int8_t  p_24, int8_t  p_25) {
        uint16_t l_360[5][2][1];
        int i, j, k;
        for (i = 0;
    i < 5;
    i++)     {
           for (j = 0;
   j < 2;
   j++)         {
              for (k = 0;
  k < 1;
  k++)                 l_360[i][j][k] = 0x8BDFL;
          }
       }
        return p_24;
    }
     static int64_t  func_26(uint64_t  p_27, const uint16_t  p_28) {
        return g_13;
    }
     static int8_t  func_35(uint64_t  p_36, int8_t  p_37, int32_t  p_38, int64_t  p_39, uint16_t  p_40) {
        return g_50[0][6][2];
    }
     static struct S0  func_60(int32_t * p_61, uint8_t  p_62, int32_t * p_63) {
        return (*g_332);
    }
     static int32_t * func_64(int32_t  p_65, uint16_t  p_66, const int64_t * p_67, int32_t * const  p_68) {
         return (*g_59);
    }
     int main (int argc, char* argv[]) {
        int i, j, k;
        int print_hash_value = 0;
        for (i = 0;
    i < 10;
    i++)     {
           for (j = 0;
   j < 6;
   j++)         {
              for (k = 0;
  k < 2;
  k++)             {
                 transparent_crc(g_831[i][j][k].f0, "g_831[i][j][k].f0", print_hash_value);
                 if (print_hash_value) printf("index = [%d][%d][%d]\n", i, j, k);
             }
          }
       }
        for (i = 0;
    i < 8;
    i++)     {
           for (j = 0;
   j < 2;
   j++)         {
          }
       }
        platform_main_end(crc32_context ^ 0xFFFFFFFFUL, print_hash_value);
    }
