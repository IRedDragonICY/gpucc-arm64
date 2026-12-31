const int dropped_item __attribute__((section(".discard_me"), used)) = 0x12345678;
const int dropped_sub __attribute__((section(".discard_me.extra"), used)) = 0x87654321;

int kept_fn(int x) {
    return x + 7;
}
