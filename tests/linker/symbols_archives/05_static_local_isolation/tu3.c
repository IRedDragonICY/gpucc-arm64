static int counter = 1000;
static int zero_buf;
static int helper(int x) { return x * 3 + counter + zero_buf; }

int run_tu3(int x) {
    counter += 20;
    zero_buf += 30;
    return helper(x);
}
