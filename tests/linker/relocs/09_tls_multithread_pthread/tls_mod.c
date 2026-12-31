_Thread_local int t_seed = 1000;
_Thread_local int t_acc;
_Thread_local long t_tag = 0x12345678L;

int tls_worker_run(int tid) {
    if (t_seed != 1000 || t_acc != 0 || t_tag != 0x12345678L) return -1;
    t_seed += tid * 10;
    for (int i = 1; i <= 100; i++) {
        t_acc += i + tid;
    }
    t_tag += tid;
    return t_seed + t_acc + (int)(t_tag - 0x12345678L);
}
