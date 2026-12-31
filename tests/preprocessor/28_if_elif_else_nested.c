/* C99 6.10.1: Deeply nested #if/#ifdef/#ifndef/#elif/#else/#endif */
#define MODE 2
#define FLAG_A

#if MODE == 0
#define RES 10
#elif MODE == 1
#define RES 20
#elif MODE == 2
  #ifdef FLAG_A
    #ifndef FLAG_B
      #if 1 + 1 == 3
        #define RES 999
      #elif 2 + 2 == 4
        #define RES 42
      #else
        #define RES 888
      #endif
    #else
      #define RES 777
    #endif
  #else
    #define RES 666
  #endif
#else
#define RES 30
#endif

int main(void) {
    return RES == 42 ? 0 : 1;
}
