/* C99 6.10.3.4: Deep 16-level object and function macro expansion chain */
#define L0 42
#define L1 L0
#define L2 L1
#define L3 L2
#define L4 L3
#define L5 L4
#define L6 L5
#define L7 L6
#define L8 L7
#define L9 L8
#define L10 L9
#define L11 L10
#define L12 L11
#define L13 L12
#define L14 L13
#define L15 L14
#define L16 L15

#define F0(x) (x)
#define F1(x) F0((x) + 1)
#define F2(x) F1((x) + 1)
#define F3(x) F2((x) + 1)
#define F4(x) F3((x) + 1)
#define F5(x) F4((x) + 1)
#define F6(x) F5((x) + 1)
#define F7(x) F6((x) + 1)
#define F8(x) F7((x) + 1)

int main(void) {
    if (L16 != 42) return 1;
    if (F8(34) != 42) return 2;
    return 0;
}
