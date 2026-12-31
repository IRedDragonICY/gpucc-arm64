/*
 * Csmith Reduced Regression Reproducer
 * Seed:              98 (c99-core: --seed 98 --no-packed-struct)
 * Failure Category:  CHECKSUM_MISMATCH (miscompilation)
 * Reduction:         cvise 4-gate (strict C99 + Clang UBSan/ASan pattern-init + GCC zero-init)
 *                    61,501 B / 897 lines -> 4,368 B / 109 lines (92.9% reduction)
 * Expected (Clang/GCC): rc=0, stdout="checksum = 6522DF69"
 * Actual   (gpucc):     rc=0, stdout="checksum = 3517E1BD"
 * Suspected Root Cause: Missing zero-initialization of trailing elements in a partially
 *                       initialized local 3D array (`int64_t l_20[10][6][3] = { ... };`,
 *                       reading `l_20[9][1][1]` which must be 0 per ISO C99 6.7.8p21).
 */
#include "csmith.h"
 struct S0 {
             signed f0 : 31;
             signed f1 : 24;
             volatile unsigned f2 : 26;
             unsigned f3 : 30;
             unsigned f4 : 21;
             volatile signed f5 : 24;
             volatile unsigned f6 : 22;
             const volatile unsigned f7 : 19;
          };
            union U1 {
             uint32_t  f0;
          };
            static volatile uint8_t g_15 = 4UL;
            static int64_t g_29 = 0xE8F7CF8FB6F85A06LL;
            static int64_t g_36 = 0xD5B6062CF9E8BFA0LL;
            static uint8_t g_38 = 0x66L;
            static uint8_t g_54 = 0UL;
            static uint16_t g_65[8] ;
            static uint64_t g_66 = 18446744073709551609UL;
            static struct S0 g_68 ;
            static struct S0 g_70 ;
            static struct S0 g_75 ;
            static struct S0 g_76 ;
            static struct S0 g_77 ;
            static struct S0 g_78 ;
            static struct S0 *g_73[8][2] ;
            static int32_t g_144[2][1][10] ;
            static union U1 g_165 ;
            static union U1 g_167 ;
            static int32_t g_409 = 0x794E8506L;
            static uint32_t g_688 = 0xB1F0673AL;
            static int32_t  func_7(int16_t  p_8, uint32_t  p_9, uint32_t  p_10, uint32_t  p_11, int16_t  p_12);
            static uint64_t  func_18(const int32_t  p_19);
            static int8_t  func_25(uint16_t  p_26, int16_t  p_27, int32_t  p_28);
            static uint8_t  func_30(uint8_t  p_31, const int16_t  p_32, int8_t  p_33, uint32_t  p_34);
            static uint8_t  func_41(const uint16_t  p_42, int64_t  p_43, int8_t  p_44, uint32_t  p_45, uint8_t * p_46);
            static uint64_t  func_1(void) {
               int64_t l_20[10][6][3] = {
       {
     {
   0xCCD2044653FFD03BLL,0x9A20B28787D6364DLL,0L}
     }
       ,{
     {
   0L,0L,0L}
     }
       ,{
     {
   0xC51978E60D743CCCLL,2L,0xDF0442E11914CC5CLL}
     }
       ,{
     {
   0x99843334ADC6F79BLL,0L,0L}
     }
       ,{
     {
   0x96D402DA3C3D2146LL,0xCCD2044653FFD03BLL,0xDF0442E11914CC5CLL}
     }
       ,{
     {
   0x96D402DA3C3D2146LL,0,0L}
     }
       ,{
     {
   0x99843334ADC6F79BLL,0,0xCCD2044653FFD03BLL}
     }
       ,{
     {
   0xC51978E60D743CCCLL,0L,0xA90C6D21CD430964LL}
     ,{
   0xC4B7C7008B15E314LL,0,0}
     ,{
   0,0xCCD2044653FFD03BLL,0xC51978E60D743CCCLL}
     ,{
   0xC51978E60D743CCCLL,8L,0}
     }
       };
              int64_t *l_35 = &g_36;
              uint8_t *l_37 = &g_38;
              uint8_t *l_53 = &g_54;
              int32_t l_375 = 6L;
              g_70.f1 ^= (g_78.f0 ^= (~(safe_sub_func_uint16_t_u_u((((safe_add_func_int32_t_s_s(func_7(((safe_div_func_uint16_t_u_u(g_15, (safe_mod_func_uint64_t_u_u(func_18(((l_20[7][3][0] && (safe_rshift_func_uint8_t_u_u(((safe_div_func_int8_t_s_s(func_25(g_29, (l_375 &= (0x40L >= func_30(l_20[7][3][0], (0 < ((--(*l_37)) & func_41((~(safe_lshift_func_uint8_t_u_s((l_20[9][1][1] , ((*l_53) = (safe_unary_minus_func_uint64_t_u((safe_mul_func_int16_t_s_s(g_29, l_20[9][1][1])))))), 0))), l_20[7][3][0], g_29, g_29, l_53))), l_20[4][5][2], l_20[7][3][0]))), g_76.f0), 0x7EL)) > g_77.f1), g_68.f1))) , l_375)), l_20[7][3][0])))) , l_375), g_76.f4, g_409, g_78.f3, g_167.f0), 0x4B2C0DC7L)) , g_66) || l_20[7][3][0]), l_20[7][3][0]))));
              return g_688;
          }
            static int32_t  func_7(int16_t  p_8, uint32_t  p_9, uint32_t  p_10, uint32_t  p_11, int16_t  p_12) {
              return p_11;
          }
            static uint64_t  func_18(const int32_t  p_19) {
              return g_165.f0;
          }
            static int8_t  func_25(uint16_t  p_26, int16_t  p_27, int32_t  p_28) {
               return p_28;
          }
            static uint8_t  func_30(uint8_t  p_31, const int16_t  p_32, int8_t  p_33, uint32_t  p_34) {
              return p_33;
          }
            static uint8_t  func_41(const uint16_t  p_42, int64_t  p_43, int8_t  p_44, uint32_t  p_45, uint8_t * p_46) {
              return (*p_46);
          }
                      int main (int argc, char* argv[]) {
              int print_hash_value = 0;
              crc32_gentab();
              func_1();
              transparent_crc(g_54, "g_54", print_hash_value);
              platform_main_end(crc32_context ^ 0xFFFFFFFFUL, print_hash_value);
              return 0;
          }
