int comm_shared __attribute__((aligned(64)));
int comm_to_strong = 4242;

int c2_read(void) {
    return comm_shared;
}
