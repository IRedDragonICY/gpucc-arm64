// CATEGORY: declarations
int ext_fn(void);
int g = ext_fn(); // expected-error@:9 {{initializer element is not (?:a compile-time )?constant}}
