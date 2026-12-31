extern int overridable_fn(int x);
extern int unoverridden_fn(int x);

int main(void) {
    if (overridable_fn(5) != 59) return 1;
    if (unoverridden_fn(5) != 27) return 2;
    return 0;
}
