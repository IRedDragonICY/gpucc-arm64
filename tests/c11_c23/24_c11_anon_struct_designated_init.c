// FLAGS: -std=c11
// Designated initializers for anonymous struct/union members (globals, locals, compound literals).

struct Config {
    int id;
    struct {
        int inner_a;
        union {
            int inner_member;
            double inner_d;
        };
        int inner_c;
    };
    int tail;
};

static struct Config g_cfg = {
    .id = 7,
    .inner_member = 42,
    .tail = 99
};

int main(void) {
    if (g_cfg.id != 7 || g_cfg.inner_a != 0 || g_cfg.inner_member != 42 ||
        g_cfg.inner_c != 0 || g_cfg.tail != 99) {
        return 1;
    }

    struct Config loc = {
        .inner_a = 10,
        .inner_d = 3.5,
        .inner_c = 30
    };
    if (loc.id != 0 || loc.inner_a != 10 || loc.inner_d != 3.5 ||
        loc.inner_c != 30 || loc.tail != 0) {
        return 2;
    }

    struct Config cl = (struct Config){ .inner_member = 123, .id = 5 };
    if (cl.id != 5 || cl.inner_member != 123 || cl.tail != 0) {
        return 3;
    }
    return 0;
}
