extern int op_add(int, int);
extern int op_sub(int, int);
extern int op_mul(int, int);
extern int op_xor(int, int);
extern int g_x;
extern int g_y;

typedef int (*op_fn_t)(int, int);

const op_fn_t ro_vtable[4] = { op_add, op_sub, op_mul, op_xor };
int *data_ptrs[2] = { &g_x, &g_y };

struct Node {
    int id;
    struct Node *next;
};

extern struct Node node_b;
struct Node node_a = { 10, &node_b };
struct Node node_b = { 20, &node_a };
