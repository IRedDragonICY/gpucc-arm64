extern int alias_func(int x);
extern int alias_var;

int use_aliases(int x) {
    alias_var += 100;
    return alias_func(x);
}
