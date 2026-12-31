// FLAGS: -std=c23
// C23 fixed-underlying-type enums: forward declarations, signedness semantics, struct packing & ABI.

enum FwdCode : unsigned short;

struct PacketHdr {
    enum FwdCode code;
    unsigned short len;
};

enum FwdCode : unsigned short {
    CODE_OK = 0,
    CODE_MAX = 65535
};

enum SignedByte : signed char {
    SB_MIN = -100,
    SB_MAX = 100
};

static_assert(sizeof(struct PacketHdr) == 4);

static enum FwdCode bump_code(enum FwdCode c) {
    return (c == CODE_OK) ? CODE_MAX : CODE_OK;
}

int main(void) {
    struct PacketHdr hdr = { CODE_OK, 128 };
    if (hdr.code != 0 || hdr.len != 128) return 1;

    enum FwdCode c2 = bump_code(hdr.code);
    if (c2 != 65535) return 2;

    enum SignedByte sb = SB_MIN;
    if (!(sb < 0)) return 3;
    if (sb + 150 != 50) return 4;

    // enum FwdCode is compatible with unsigned short (not int)
    if (_Generic(c2, enum FwdCode: 1, int: 2, default: 0) != 1) return 5;
    if (_Generic(c2, unsigned short: 1, int: 2, default: 0) != 1) return 6;
    return 0;
}
