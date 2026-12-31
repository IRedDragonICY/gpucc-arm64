int real_func(int x) {
    return x * 3 + 7;
}
int alias_func(int x) __attribute__((alias("real_func")));

int real_var = 1337;
extern int alias_var __attribute__((alias("real_var")));
