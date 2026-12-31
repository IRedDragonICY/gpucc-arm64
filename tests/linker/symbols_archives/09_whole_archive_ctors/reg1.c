extern void register_item(int v);

__attribute__((constructor))
static void reg1_init(void) {
    register_item(10);
}
