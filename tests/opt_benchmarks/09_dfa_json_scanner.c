#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define BUF_CAP 131072
#define BASE_PASSES 40

static volatile uint32_t g_seed = 0x85EBCA6Bu;
static volatile uint64_t g_sink = 0;

typedef struct {
    uint64_t tok_count;
    uint64_t str_hash;
    uint64_t num_acc;
    uint64_t kw_acc;
    uint64_t punct_acc;
} ScanStats;

enum DfaState {
    ST_TOP = 0,
    ST_STRING,
    ST_STRING_ESC,
    ST_NUMBER,
    ST_IDENT,
    ST_COMMENT
};

__attribute__((noinline))
static ScanStats dfa_scan_json(const char *buf, size_t len, uint64_t init_salt) {
    ScanStats st;
    st.tok_count = 0;
    st.str_hash = 0xCBF29CE484222325ULL ^ init_salt;
    st.num_acc = 0;
    st.kw_acc = 0;
    st.punct_acc = 0;

    int mode = ST_TOP;
    uint64_t cur_num = 0;
    uint64_t cur_id = 0;
    uint32_t id_len = 0;

    for (size_t i = 0; i < len; i++) {
        unsigned char ch = (unsigned char)buf[i];
        switch (mode) {
            case ST_TOP:
                switch (ch) {
                    case ' ':
                    case '\t':
                    case '\r':
                    case '\n':
                        break;
                    case '{':
                        st.tok_count++;
                        st.punct_acc = st.punct_acc * 131ULL + 1ULL;
                        break;
                    case '}':
                        st.tok_count++;
                        st.punct_acc = st.punct_acc * 131ULL + 2ULL;
                        break;
                    case '[':
                        st.tok_count++;
                        st.punct_acc = st.punct_acc * 131ULL + 3ULL;
                        break;
                    case ']':
                        st.tok_count++;
                        st.punct_acc = st.punct_acc * 131ULL + 4ULL;
                        break;
                    case ':':
                        st.tok_count++;
                        st.punct_acc = st.punct_acc * 131ULL + 5ULL;
                        break;
                    case ',':
                        st.tok_count++;
                        st.punct_acc = st.punct_acc * 131ULL + 6ULL;
                        break;
                    case '"':
                        st.tok_count++;
                        mode = ST_STRING;
                        break;
                    case '/':
                        mode = ST_COMMENT;
                        break;
                    case '-':
                    case '0': case '1': case '2': case '3': case '4':
                    case '5': case '6': case '7': case '8': case '9':
                        st.tok_count++;
                        cur_num = (ch == '-') ? 0ULL : (uint64_t)(ch - '0');
                        mode = ST_NUMBER;
                        break;
                    default:
                        if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_') {
                            st.tok_count++;
                            cur_id = (uint64_t)ch;
                            id_len = 1u;
                            mode = ST_IDENT;
                        }
                        break;
                }
                break;

            case ST_STRING:
                if (ch == '\\') {
                    mode = ST_STRING_ESC;
                } else if (ch == '"') {
                    st.str_hash ^= 0xFFULL;
                    st.str_hash *= 0x100000001B3ULL;
                    mode = ST_TOP;
                } else {
                    st.str_hash ^= (uint64_t)ch;
                    st.str_hash *= 0x100000001B3ULL;
                }
                break;

            case ST_STRING_ESC:
                switch (ch) {
                    case 'n':  st.str_hash ^= 10ULL; break;
                    case 't':  st.str_hash ^= 9ULL;  break;
                    case 'r':  st.str_hash ^= 13ULL; break;
                    case '"':  st.str_hash ^= 34ULL; break;
                    case '\\': st.str_hash ^= 92ULL; break;
                    default:   st.str_hash ^= (uint64_t)ch; break;
                }
                st.str_hash *= 0x100000001B3ULL;
                mode = ST_STRING;
                break;

            case ST_NUMBER:
                if (ch >= '0' && ch <= '9') {
                    cur_num = cur_num * 10ULL + (uint64_t)(ch - '0');
                } else if (ch == '.' || ch == 'e' || ch == 'E' || ch == '+') {
                    cur_num = (cur_num << 3) ^ (uint64_t)ch;
                } else {
                    st.num_acc += cur_num ^ (cur_num >> 17);
                    mode = ST_TOP;
                    i--;
                }
                break;

            case ST_IDENT:
                if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
                    (ch >= '0' && ch <= '9') || ch == '_') {
                    cur_id = cur_id * 33ULL + (uint64_t)ch;
                    id_len++;
                } else {
                    st.kw_acc += (cur_id ^ ((uint64_t)id_len << 24));
                    mode = ST_TOP;
                    i--;
                }
                break;

            case ST_COMMENT:
                if (ch == '\n') {
                    mode = ST_TOP;
                }
                break;
        }
    }
    if (mode == ST_NUMBER) st.num_acc += cur_num;
    if (mode == ST_IDENT) st.kw_acc += cur_id;
    return st;
}

__attribute__((noinline))
static uint64_t run_bench(int passes, uint32_t seed) {
    static const char *snippets[8] = {
        "{\"id\": 481516, \"name\": \"alpha_node\", \"ok\": true, \"vals\": [12, -34, 56.75]},\n",
        "{\"id\": 2342, \"msg\": \"line1\\nline2\\t\\\"quoted\\\"\", \"ok\": false, \"tag\": null},\n",
        "// synthetic line comment inside token buffer\n",
        "{\"vec\": [100, 200, 300, 400, 500], \"rate\": 3.14159e+2, \"active\": true},\n",
        "{\"nested\": {\"a\": 1, \"b\": 2, \"c\": [true, false, null, 998877]}},\n",
        "{\"ident_key\": \"path\\\\to\\\\bin\", \"count\": 0, \"delta\": -9012},\n",
        "{\"hex_tag\": \"deadbeef\", \"items\": [7, 14, 21, 28, 35, 42, 49, 56]},\n",
        "{\"status\": true, \"metrics\": {\"ms\": 19.25, \"bytes\": 65536}}\n"
    };

    char *buf = (char *)malloc(BUF_CAP + 1);
    if (!buf) return 0;

    uint32_t s = seed;
    size_t pos = 0;
    buf[pos++] = '[';
    while (pos + 128 < BUF_CAP) {
        s = s * 1664525u + 1013904223u;
        const char *snip = snippets[(s >> 29) & 7u];
        size_t slen = strlen(snip);
        memcpy(buf + pos, snip, slen);
        pos += slen;
    }
    buf[pos++] = ']';
    buf[pos] = '\0';

    uint64_t acc = 0x9E3779B97F4A7C15ULL;
    for (int p = 0; p < passes; p++) {
        ScanStats r = dfa_scan_json(buf, pos, (uint64_t)p * 0x517CC1B7ULL);
        acc ^= r.tok_count + (r.str_hash << 1);
        acc ^= (r.num_acc * 0x9E3779B185EBCA87ULL) ^ r.kw_acc ^ r.punct_acc;
        acc = (acc << 19) | (acc >> 45);
    }

    free(buf);
    return acc;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int passes = BASE_PASSES / div;
    if (passes < 1) passes = 1;

    uint64_t csum = run_bench(passes, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x4F20F5BB452AABAAULL;
    const uint64_t expected_quick = 0xADEE971ECC651771ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL dfa_json_scanner: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL dfa_json_scanner(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH dfa_json_scanner checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
