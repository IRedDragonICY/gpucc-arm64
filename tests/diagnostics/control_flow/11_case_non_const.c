// CATEGORY: control_flow
int f(int x, int y) {
    switch (x) {
    case y: // expected-error@:5|10 {{case label does not reduce to an integer constant|expression is not an integer constant expression}}
        return 1;
    }
    return 0;
}
