static int counter = 10;
static int zero_buf;
static int helper(int x) { return x + counter + zero_buf; }

int run_tu1(int x) {
    counter += 1;
    zero_buf += 2;
    return helper(x);
}
