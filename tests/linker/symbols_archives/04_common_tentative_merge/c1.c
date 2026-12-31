int comm_shared;
int comm_to_strong;

void c1_write(int v) {
    comm_shared = v;
}
