// Switch-inside-loop bytecode VM interpreter with 18 opcodes mixing dense (0..11),
// negative (-7, -1), and sparse (100, 255, 1024, 4096) case labels + default.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

enum OpCode {
    OP_NOP   = 0,
    OP_IMM   = 1,
    OP_ADD   = 2,
    OP_SUB   = 3,
    OP_MUL   = 4,
    OP_DIV   = 5,
    OP_MOD   = 6,
    OP_XOR   = 7,
    OP_SHL   = 8,
    OP_SHR   = 9,
    OP_DUP   = 10,
    OP_SWAP  = 11,
    OP_LOAD  = 100,
    OP_STORE = 255,
    OP_JZ    = 1024,
    OP_JMP   = 4096,
    OP_NEG   = -1,
    OP_HALT  = -7
};

struct Instr {
    int op;
    int arg;
};

__attribute__((noinline))
static int64_t run_vm(const struct Instr *prog, int prog_len, int64_t *mem) {
    int64_t st[32];
    int sp = 0;
    int pc = 0;
    int steps = 0;

    while (pc >= 0 && pc < prog_len && steps < 500) {
        struct Instr in = prog[pc++];
        steps++;
        switch (in.op) {
            case OP_NOP:
                break;
            case OP_IMM:
                st[sp++] = (int64_t)in.arg;
                break;
            case OP_ADD:
                st[sp - 2] = st[sp - 2] + st[sp - 1];
                sp--;
                break;
            case OP_SUB:
                st[sp - 2] = st[sp - 2] - st[sp - 1];
                sp--;
                break;
            case OP_MUL:
                st[sp - 2] = st[sp - 2] * st[sp - 1];
                sp--;
                break;
            case OP_DIV:
                st[sp - 2] = (st[sp - 1] != 0) ? (st[sp - 2] / st[sp - 1]) : 0;
                sp--;
                break;
            case OP_MOD:
                st[sp - 2] = (st[sp - 1] != 0) ? (st[sp - 2] % st[sp - 1]) : 0;
                sp--;
                break;
            case OP_XOR:
                st[sp - 2] = (int64_t)((uint64_t)st[sp - 2] ^ (uint64_t)st[sp - 1]);
                sp--;
                break;
            case OP_SHL:
                st[sp - 1] = (int64_t)((uint64_t)st[sp - 1] << (in.arg & 31));
                break;
            case OP_SHR:
                st[sp - 1] = (int64_t)((uint64_t)st[sp - 1] >> (in.arg & 31));
                break;
            case OP_DUP:
                st[sp] = st[sp - 1];
                sp++;
                break;
            case OP_SWAP: {
                int64_t t = st[sp - 1];
                st[sp - 1] = st[sp - 2];
                st[sp - 2] = t;
                break;
            }
            case OP_LOAD:
                st[sp++] = mem[in.arg & 7];
                break;
            case OP_STORE:
                mem[in.arg & 7] = st[--sp];
                break;
            case OP_JZ:
                if (st[--sp] == 0) pc = in.arg;
                break;
            case OP_JMP:
                pc = in.arg;
                break;
            case OP_NEG:
                st[sp - 1] = -st[sp - 1];
                break;
            case OP_HALT:
                return (sp > 0 ? st[sp - 1] : 0) + (int64_t)steps * 1000000LL;
            default:
                // Unknown opcode adds arg + 1 to top of stack
                st[sp - 1] += (int64_t)(in.arg + 1);
                break;
        }
    }
    return -1;
}

int main(void) {
    // Program computes loop sum_{i=1..8} ((i * 7 + 3) ^ (i << 2)) into mem[0], plus arithmetic checks
    static const struct Instr prog[] = {
        {OP_IMM, 0},       // 0
        {OP_STORE, 0},     // 1: mem[0] = 0 (acc)
        {OP_IMM, 8},       // 2
        {OP_STORE, 1},     // 3: mem[1] = 8 (i)
        {OP_LOAD, 1},      // 4: loop_top
        {OP_JZ, 25},       // 5: if i == 0 goto post
        {OP_LOAD, 1},      // 6
        {OP_IMM, 7},       // 7
        {OP_MUL, 0},       // 8: i * 7
        {OP_IMM, 3},       // 9
        {OP_ADD, 0},       // 10: i * 7 + 3
        {OP_LOAD, 1},      // 11
        {OP_SHL, 2},       // 12: i << 2
        {OP_XOR, 0},       // 13: (i*7+3) ^ (i<<2)
        {OP_LOAD, 0},      // 14
        {OP_ADD, 0},       // 15
        {777, 4},          // 16: default branch (+5)
        {OP_STORE, 0},     // 17: mem[0] = updated acc
        {OP_LOAD, 1},      // 18
        {OP_IMM, 1},       // 19
        {OP_SUB, 0},       // 20
        {OP_DUP, 0},       // 21
        {OP_STORE, 1},     // 22: mem[1] = i - 1
        {OP_JZ, 25},       // 23: if (i-1)==0 goto post
        {OP_JMP, 4},       // 24: goto loop_top
        {OP_LOAD, 0},      // 25: post
        {OP_IMM, 100},     // 26
        {OP_SWAP, 0},      // 27
        {OP_DIV, 0},       // 28: acc / 100 -> Wait: SWAP puts acc on top! 100 / acc or let's load & mod
        {OP_LOAD, 0},      // 29
        {OP_ADD, 0},       // 30
        {OP_SHR, 1},       // 31
        {OP_NEG, 0},       // 32
        {OP_NEG, 0},       // 33
        {OP_IMM, 97},      // 34
        {OP_MOD, 0},       // 35
        {OP_LOAD, 0},      // 36
        {OP_ADD, 0},       // 37
        {OP_NOP, 0},       // 38
        {OP_HALT, 0}       // 39
    };

    int64_t mem[8] = {0};
    mem[2] = g_seed;
    int64_t res = run_vm(prog, (int)(sizeof(prog) / sizeof(prog[0])), mem);

    int64_t exp_acc = 0;
    for (int i = 8; i >= 1; --i) {
        exp_acc += ((i * 7 + 3) ^ (i << 2)) + 5;
    }
    if (mem[0] != exp_acc || res <= 0) {
        printf("FAIL 13_bytecode_vm_switch_loop mem0=%lld exp=%lld res=%lld\n",
               (long long)mem[0], (long long)exp_acc, (long long)res);
        return 1;
    }

    uint64_t cks = (uint64_t)res ^ ((uint64_t)mem[0] << 16);
    printf("OK 13_bytecode_vm_switch_loop checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
