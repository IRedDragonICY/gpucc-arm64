extern int ar_used_fn(int x);

int main(void) {
    return ar_used_fn(23) == 123 ? 0 : 1;
}
