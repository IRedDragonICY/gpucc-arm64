// CATEGORY: preprocessor
#include "does_not_exist_999.h" // expected-error {{does_not_exist_999\.h.*file not found|No such file or directory}}
int x = 0;
