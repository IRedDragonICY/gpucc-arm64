extern int w_overridden;
extern int w_kept;

int main(void) {
    if (w_overridden != 555) return 1;
    if (w_kept != 77) return 2;
    return 0;
}
