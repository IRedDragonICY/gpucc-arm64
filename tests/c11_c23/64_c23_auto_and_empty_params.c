// FLAGS: -std=c23
// C23 auto type inference and empty parameter list () meaning (void).

static int zero_arg_fn() {
    return 77;
}

int main() {
    auto i = 42;
    auto d = 3.5;
    const auto ci = 100;
    auto p = &i;
    auto np = nullptr;

    if (_Generic(i, int: 1, default: 0) != 1) return 1;
    if (_Generic(d, double: 1, default: 0) != 1) return 2;
    if (_Generic(&ci, const int *: 1, int *: 2, default: 0) != 1) return 3;
    if (_Generic(p, int *: 1, default: 0) != 1) return 4;
    if (np != nullptr) return 5;
    if (*p != 42 || ci != 100 || d != 3.5) return 6;
    if (zero_arg_fn() != 77) return 7;
    return 0;
}
