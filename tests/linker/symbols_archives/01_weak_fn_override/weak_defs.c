__attribute__((weak)) int overridable_fn(int x) {
    return x + 11;
}

__attribute__((weak)) int unoverridden_fn(int x) {
    return x + 22;
}
