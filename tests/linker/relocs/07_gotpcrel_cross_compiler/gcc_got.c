extern int shared_val;
extern int target_fn(int x);

int gcc_call_via_got(int x) {
    shared_val += x;
    return target_fn(shared_val);
}
