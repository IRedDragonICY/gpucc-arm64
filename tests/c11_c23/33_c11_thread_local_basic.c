// FLAGS: -std=c11
// _Thread_local initialized (.tdata), zero-initialized (.tbss), static, block-scope, struct & array.

struct TlsPoint {
    int x;
    int y;
};

_Thread_local int tls_a = 123;
_Thread_local long tls_b;
static _Thread_local int tls_c = -42;
static _Thread_local struct TlsPoint tls_pt = { 7, 8 };
static _Thread_local int tls_arr[4] = { 1, 2, 3, 4 };

static int bump_block_tls(int delta) {
    static _Thread_local int local_calls = 10;
    local_calls += delta;
    return local_calls;
}

int main(void) {
    if (tls_a != 123) return 1;
    if (tls_b != 0L) return 2;
    if (tls_c != -42) return 3;
    if (tls_pt.x != 7 || tls_pt.y != 8) return 4;
    if (tls_arr[0] + tls_arr[1] + tls_arr[2] + tls_arr[3] != 10) return 5;

    int *pa = &tls_a;
    *pa = 456;
    if (tls_a != 456) return 6;

    tls_b = 987654321L;
    tls_pt.x += 10;
    tls_arr[2] = 30;
    if (tls_b != 987654321L || tls_pt.x != 17 || tls_arr[2] != 30) return 7;

    if (bump_block_tls(5) != 15) return 8;
    if (bump_block_tls(7) != 22) return 9;
    return 0;
}
