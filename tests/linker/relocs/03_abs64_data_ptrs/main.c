typedef int (*op_fn_t)(int, int);
extern const op_fn_t ro_vtable[4];
extern int *data_ptrs[2];

struct Node {
    int id;
    struct Node *next;
};
extern struct Node node_a;
extern struct Node node_b;

int main(void) {
    if (ro_vtable[0](12, 5) != 17) return 1;
    if (ro_vtable[1](12, 5) != 7) return 2;
    if (ro_vtable[2](12, 5) != 60) return 3;
    if (ro_vtable[3](12, 5) != 9) return 4;
    if (*data_ptrs[0] != 100 || *data_ptrs[1] != 200) return 5;
    *data_ptrs[0] += 50;
    if (*data_ptrs[0] != 150) return 6;
    if (node_a.next != &node_b || node_b.next != &node_a) return 7;
    if (node_a.next->id != 20 || node_b.next->id != 10) return 8;
    return 0;
}
