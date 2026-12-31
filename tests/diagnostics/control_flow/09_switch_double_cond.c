// CATEGORY: control_flow
int f(double d) {
    switch (d) { // expected-error@:5|13 {{switch quantity not an integer|statement requires expression of integer type}}
    case 1:
        return 1;
    }
    return 0;
}
