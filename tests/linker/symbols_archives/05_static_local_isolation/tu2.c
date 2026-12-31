static int counter = 100;
static int zero_buf;
static int helper(int x) { return x * 2 + counter + zero_buf; }

int run_tu2(int x) {
    counter += 5;
    zero_buf += 10;
    return helper(x);
}
