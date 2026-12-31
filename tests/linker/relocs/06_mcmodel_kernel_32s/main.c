extern long k_table[4];
extern long (*k_fn)(long);
extern long k_compute(long x);

int main(void) {
    k_fn = k_compute;
    long r = k_fn(2);
    if (r != 3014L) return 1;
    k_table[1] = 2500L;
    if (k_fn(1) != 2507L) return 2;
    return 0;
}
