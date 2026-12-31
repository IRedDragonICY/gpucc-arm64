long k_table[4] = { 1000L, 2000L, 3000L, 4000L };
long (*k_fn)(long) = 0;

long k_compute(long x) {
    return k_table[x & 3] + x * 7L;
}
