extern int gcc_call_via_got(int x);
extern int shared_val;

int main(void) {
    int r = gcc_call_via_got(10);
    /* shared_val = 50, target_fn(50) = 103 */
    if (shared_val != 50) return 1;
    if (r != 103) return 2;
    return 0;
}
