extern int definitely_missing_external_sym_xyz(void);

int ar_unused_fn(void) {
    return definitely_missing_external_sym_xyz();
}
