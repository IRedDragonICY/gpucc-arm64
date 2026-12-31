/* C99 6.10.7: Null directive '#' and arbitrary horizontal whitespace */
#
   #   
   #   define   WS_A   17
	#	define	WS_B	25
   #   if   WS_A + WS_B == 42
   #     define WS_OK 1
   #   else
   #     define WS_OK 0
   #   endif

int main(void) {
    return (WS_OK == 1 && WS_A + WS_B == 42) ? 0 : 1;
}
