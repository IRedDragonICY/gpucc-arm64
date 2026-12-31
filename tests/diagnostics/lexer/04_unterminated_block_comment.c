// CATEGORY: lexer
int x = 1;
// expected-error@+1 {{unterminated comment|unterminated /\* comment}}
/* this block comment is never closed
