#include <pthread.h>
#include <stdint.h>

extern _Thread_local int t_seed;
extern _Thread_local int t_acc;
extern int tls_worker_run(int tid);

struct Arg {
    int tid;
    int result;
};

static void *worker(void *p) {
    struct Arg *a = (struct Arg *)p;
    a->result = tls_worker_run(a->tid);
    return 0;
}

int main(void) {
    t_seed = 9999;
    t_acc = 42;

    pthread_t th[4];
    struct Arg args[4];
    for (int i = 0; i < 4; i++) {
        args[i].tid = i + 1;
        args[i].result = -999;
        if (pthread_create(&th[i], 0, worker, &args[i]) != 0) return 1;
    }
    for (int i = 0; i < 4; i++) {
        if (pthread_join(th[i], 0) != 0) return 2;
        int tid = i + 1;
        /* sum(1..100) = 5050; expected = (1000 + 10*tid) + (5050 + 100*tid) + tid */
        int expected = 6050 + 111 * tid;
        if (args[i].result != expected) return 10 + i;
    }
    if (t_seed != 9999 || t_acc != 42) return 20;
    return 0;
}
