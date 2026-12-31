#!/usr/bin/env python3
"""
Phase 2 Upstream Benchmark Functional Verification Harness.

Compiles and functionally verifies 5 real-world C99 benchmark codebases in isolated
temporary build directories (/tmp/gpucc_bench_verify_<bench>_<pid>/), without ever
modifying /root/gpucc/benchmarks/:
  1. zlib 1.3.1    - libz.a + upstream test/example.c + test/minigzip.c roundtrip check
  2. lua 5.4.7     - lua interpreter + comprehensive VM/stdlib/GC/coroutine/pack test suite
  3. sqlite 3.47   - sqlite3 shell + transactions/indexes/joins/CTEs/windows/triggers/integrity_check
  4. mbedtls 2.28  - libmbedcrypto + libmbedx509 + libmbedtls + built-in mbedtls_*_self_test(1) suites
  5. zstd 1.5.6    - libzstd + multi-level (1,3,9,19) single-shot & streaming roundtrip + XXH64 check

When running a non-gcc compiler (clang, gpucc, gpucc-client), also verifies bit-identical
deterministic stdout against the gcc golden reference (unless --no-compare-gcc is passed).
"""

import argparse
import concurrent.futures
import glob
import hashlib
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
BENCH_DIR = ROOT / "benchmarks"
ALL_BENCHES = ["zlib", "lua", "sqlite", "mbedtls", "zstd"]


def run_cmd(
    cmd: List[str],
    timeout: float,
    env: Optional[Dict[str, str]] = None,
    cwd: Optional[str] = None,
    input_bytes: Optional[bytes] = None,
) -> Tuple[int, bytes, bytes, bool, float]:
    """Run subprocess in its own process group and SIGKILL the whole group on timeout."""
    t0 = time.perf_counter()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE if input_bytes is not None else subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        cwd=cwd,
        env=env,
        start_new_session=True,
    )
    timed_out = False
    try:
        out_b, err_b = proc.communicate(input=input_bytes, timeout=timeout)
    except subprocess.TimeoutExpired:
        timed_out = True
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            out_b, err_b = proc.communicate(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            out_b, err_b = b"", b""
    elapsed = time.perf_counter() - t0
    rc = -9 if timed_out else proc.returncode
    return rc, out_b or b"", err_b or b"", timed_out, elapsed


def default_compiler_bin(compiler: str) -> str:
    if compiler == "gcc":
        return shutil.which("gcc") or "gcc"
    if compiler == "clang":
        return shutil.which("clang") or "clang"
    if compiler == "gpucc":
        return str(ROOT / "build" / "gpucc")
    if compiler == "gpucc-client":
        return str(ROOT / "build" / "gpucc-client")
    raise ValueError(f"Unknown compiler: {compiler}")


class BenchCompiler:
    def __init__(
        self,
        compiler: str,
        compiler_bin: Optional[str],
        daemon_sock: Optional[str],
        verify: bool,
        compile_timeout: float,
        jobs: int,
    ):
        self.compiler = compiler
        self.compiler_bin = compiler_bin or default_compiler_bin(compiler)
        self.verify = verify
        self.compile_timeout = compile_timeout
        self.jobs = max(1, jobs)
        self.supports_timeout_flag = False
        self.timeout_flag_equals = False
        self._owned_sock: Optional[str] = None
        if compiler == "gpucc-client":
            if daemon_sock:
                self.daemon_sock = daemon_sock
            else:
                self.daemon_sock = f"/tmp/gpucc_bench_verify_sock_{os.getpid()}.sock"
                self._owned_sock = self.daemon_sock
        else:
            self.daemon_sock = None

        if self.compiler in ("gpucc", "gpucc-client") and os.path.exists(self.compiler_bin):
            self._probe_flags()

    def _probe_flags(self) -> None:
        probe_bin = self.compiler_bin
        if self.compiler == "gpucc-client":
            sib = os.path.join(os.path.dirname(self.compiler_bin), "gpucc")
            if os.path.exists(sib):
                probe_bin = sib
        _, out_b, err_b, _, _ = run_cmd([probe_bin, "--help"], timeout=5)
        h = (out_b + err_b).decode("utf-8", errors="replace")
        if "--timeout-ms=" in h:
            self.supports_timeout_flag = True
            self.timeout_flag_equals = True
        elif "--timeout-ms" in h:
            self.supports_timeout_flag = True
            self.timeout_flag_equals = False

    def compile_sources(
        self,
        sources: List[str],
        out_dir: str,
        common_flags: List[str],
        cpu_extra_flags: Optional[List[str]] = None,
    ) -> Tuple[List[str], float]:
        """Compile a list of .c files into out_dir and return sorted .o paths + compile time."""
        os.makedirs(out_dir, exist_ok=True)
        t0 = time.perf_counter()

        if self.compiler in ("gpucc", "gpucc-client"):
            timeout_ms = max(2000, int(self.compile_timeout * 1000))
            env = os.environ.copy()
            env["GPUCC_TIMEOUT_MS"] = str(timeout_ms)
            cmd = [self.compiler_bin]
            if self.compiler == "gpucc-client" and self.daemon_sock:
                cmd += ["--daemon-sock", self.daemon_sock]
            if self.verify:
                cmd.append("--verify")
            if self.supports_timeout_flag:
                if self.timeout_flag_equals:
                    cmd.append(f"--timeout-ms={timeout_ms}")
                else:
                    cmd += ["--timeout-ms", str(timeout_ms)]
            cmd += ["--outdir", out_dir, "--batch-size", "128"] + common_flags + sources
            rc, out_b, err_b, to, _ = run_cmd(cmd, timeout=self.compile_timeout, env=env)
            if to:
                raise RuntimeError(f"COMPILE_TIMEOUT ({self.compile_timeout}s) for {self.compiler}")
            if rc != 0:
                msg = (err_b or out_b).decode("utf-8", errors="replace")[-1000:]
                raise RuntimeError(f"COMPILE_FAIL (rc={rc}): {msg}")
            objs = sorted(glob.glob(os.path.join(out_dir, "*.o")))
            if len(objs) < len(sources):
                raise RuntimeError(
                    f"COMPILE_FAIL: expected {len(sources)} objects, produced {len(objs)}"
                )
            return objs, time.perf_counter() - t0

        # CPU compiler (gcc / clang): compile in parallel
        extra = cpu_extra_flags or ["-std=c99", "-O2", "-w"]
        objs: List[str] = []

        def compile_one(idx_src: Tuple[int, str]) -> str:
            idx, src = idx_src
            stem = Path(src).stem
            obj = os.path.join(out_dir, f"{idx:04d}_{stem}.o")
            cmd = [self.compiler_bin] + extra + common_flags + ["-c", src, "-o", obj]
            rc, out_b, err_b, to, _ = run_cmd(cmd, timeout=self.compile_timeout)
            if to:
                raise RuntimeError(f"COMPILE_TIMEOUT compiling {src}")
            if rc != 0 or not os.path.isfile(obj):
                msg = (err_b or out_b).decode("utf-8", errors="replace")[-800:]
                raise RuntimeError(f"COMPILE_FAIL {src} (rc={rc}): {msg}")
            return obj

        with concurrent.futures.ThreadPoolExecutor(max_workers=min(self.jobs, len(sources))) as ex:
            futs = [ex.submit(compile_one, item) for item in enumerate(sources)]
            for fut in concurrent.futures.as_completed(futs):
                objs.append(fut.result())

        objs.sort()
        return objs, time.perf_counter() - t0

    def link(self, inputs: List[str], out_bin: str, link_flags: List[str]) -> float:
        linker = "clang" if self.compiler == "clang" else "gcc"
        cmd = [linker] + inputs + link_flags + ["-o", out_bin]
        rc, out_b, err_b, to, dt = run_cmd(cmd, timeout=self.compile_timeout)
        if to:
            raise RuntimeError(f"LINK_TIMEOUT linking {out_bin}")
        if rc != 0 or not os.path.isfile(out_bin):
            msg = (err_b or out_b).decode("utf-8", errors="replace")[-800:]
            raise RuntimeError(f"LINK_FAIL {out_bin} (rc={rc}): {msg}")
        return dt

    def archive(self, objs: List[str], out_a: str) -> float:
        if os.path.exists(out_a):
            os.unlink(out_a)
        cmd = ["ar", "rcs", out_a] + objs
        rc, out_b, err_b, to, dt = run_cmd(cmd, timeout=self.compile_timeout)
        if to or rc != 0 or not os.path.isfile(out_a):
            msg = (err_b or out_b).decode("utf-8", errors="replace")[-400:]
            raise RuntimeError(f"ARCHIVE_FAIL {out_a} (rc={rc}): {msg}")
        return dt

    def cleanup(self) -> None:
        if self._owned_sock:
            try:
                run_cmd(
                    [self.compiler_bin, "--daemon-stop", "--daemon-sock", self._owned_sock],
                    timeout=5,
                )
            except Exception:
                pass
            if os.path.exists(self._owned_sock):
                try:
                    os.unlink(self._owned_sock)
                except OSError:
                    pass
            self._owned_sock = None


# ---------------------------------------------------------------------------
# Benchmark-Specific Verification Suites
# ---------------------------------------------------------------------------

LUA_TEST_SCRIPT = r"""
-- Comprehensive Lua 5.4.7 functional verification suite
local results = {}
local function record(name, val)
    results[#results + 1] = name .. "=" .. tostring(val)
end

-- 1. Closures, shared upvalues, and tail recursion
local function make_counter(start, step)
    local cur = start
    local function inc(n)
        cur = cur + step * (n or 1)
        return cur
    end
    local function peek() return cur end
    return inc, peek
end
local inc1, peek1 = make_counter(10, 3)
local inc2, peek2 = make_counter(-5, 7)
for i = 1, 20 do inc1(i % 4) inc2((i + 1) % 3) end
local function tail_sum(n, acc)
    if n <= 0 then return acc end
    return tail_sum(n - 1, acc + n)
end
record("closures", string.format("%d:%d:%d", peek1(), peek2(), tail_sum(5000, 0)))

-- 2. Coroutines (producer-filter-consumer pipeline)
local function producer(n)
    return coroutine.create(function()
        for i = 1, n do
            coroutine.yield(i * i - i + 1)
        end
    end)
end
local function filter(co)
    return coroutine.create(function()
        while true do
            local ok, v = coroutine.resume(co)
            if not ok or v == nil then break end
            if v % 3 ~= 0 then coroutine.yield(v) end
        end
    end)
end
local pipe = filter(producer(120))
local co_sum, co_cnt = 0, 0
while true do
    local ok, v = coroutine.resume(pipe)
    assert(ok, "coroutine failed")
    if v == nil then break end
    co_sum = co_sum + v
    co_cnt = co_cnt + 1
end
record("coroutines", string.format("%d:%d", co_cnt, co_sum))

-- 3. Metatables & metamethods
local Vec = {}
Vec.__index = Vec
function Vec.new(x, y) return setmetatable({x = x, y = y}, Vec) end
function Vec.__add(a, b) return Vec.new(a.x + b.x, a.y + b.y) end
function Vec.__mul(a, s) return Vec.new(a.x * s, a.y * s) end
function Vec.__eq(a, b) return a.x == b.x and a.y == b.y end
function Vec.__lt(a, b) return (a.x*a.x + a.y*a.y) < (b.x*b.x + b.y*b.y) end
function Vec.__tostring(v) return string.format("(%d,%d)", v.x, v.y) end
function Vec.__call(v, k) return v.x * k + v.y end
local v1 = Vec.new(3, 4)
local v2 = Vec.new(5, -2)
local v3 = (v1 + v2) * 3
assert(v3 == Vec.new(24, 6))
assert(v1 < v2)
record("metatables", string.format("%s:%d", tostring(v3), v3(10)))

-- 4. Pattern matching, captures, balanced match, frontier
local text = "alpha=12, beta=(x+(y*2)), gamma=345, delta=(a(b)c), eps=99"
local kvs = {}
for k, v in string.gmatch(text, "(%a+)=(%d+)") do
    kvs[#kvs + 1] = k .. ":" .. v
end
local parens = {}
for b in string.gmatch(text, "%b()") do
    parens[#parens + 1] = b
end
local replaced, nrep = string.gsub("foo bar baz foo_2 foo", "%f[%w]foo%f[%W]", "QUX")
record("patterns", table.concat(kvs, ";") .. "|" .. table.concat(parens, ";") .. "|" .. replaced .. "#" .. nrep)

-- 5. table.sort, table.move, table.concat
local arr = {}
local st = 1234567
for i = 1, 250 do
    st = (st * 1103515245 + 12345) % 2147483648
    arr[i] = {id = i, key = st % 97}
end
table.sort(arr, function(a, b)
    if a.key ~= b.key then return a.key < b.key end
    return a.id < b.id
end)
for i = 2, #arr do
    assert(arr[i-1].key < arr[i].key or (arr[i-1].key == arr[i].key and arr[i-1].id < arr[i].id))
end
local sort_sig = 0
for i = 1, #arr do sort_sig = (sort_sig * 31 + arr[i].id * 7 + arr[i].key) % 1000000007 end
record("table_sort", sort_sig)

-- 6. GC stress + weak table eviction
local weak = setmetatable({}, {__mode = "v"})
for i = 1, 4000 do
    local t = {a = i, b = tostring(i * 17), c = function() return i end}
    weak[i] = t
end
collectgarbage("collect")
collectgarbage("collect")
local survivors = 0
for _ in pairs(weak) do survivors = survivors + 1 end
assert(survivors == 0, "weak table entries survived full GC: " .. survivors)
record("gc_stress", "survivors=" .. survivors)

-- 7. 64-bit integer & float arithmetic + bitwise ops
local i64 = (1 << 60) - 123456789
local bops = ((i64 & 0xFFFFFFFFFFFF) | 0x5A5A) ~ (i64 >> 17)
local idiv = (-1000003) // 7
local imod = (-1000003) % 7
assert(idiv * 7 + imod == -1000003)
local flt = math.floor((math.sqrt(2.0) * 1000000.0) + 0.5)
local trig = math.floor((math.sin(0.5) * math.sin(0.5) + math.cos(0.5) * math.cos(0.5)) * 1000000.0 + 0.5)
assert(trig == 1000000)
record("math64", string.format("%d:%d:%d:%d:%d", bops, idiv, imod, flt, trig))

-- 8. string.pack / string.unpack (little & big endian)
local blob = string.pack("<i1i2i4i8I4f d s2 z", -42, -12345, 0x12345678, -9876543210123, 0xDEADBEEF, 3.25, -123.625, "hello_lua", "zstr")
local u1, u2, u3, u4, u5, u6, u7, u8, u9, pos = string.unpack("<i1i2i4i8I4f d s2 z", blob)
assert(u1 == -42 and u2 == -12345 and u3 == 0x12345678 and u4 == -9876543210123 and u5 == 0xDEADBEEF)
assert(u6 == 3.25 and u7 == -123.625 and u8 == "hello_lua" and u9 == "zstr" and pos == #blob + 1)
local be = string.pack(">I4i8", 0xCAFEBABE, 0x0102030405060708)
local b1, b2 = string.unpack(">I4i8", be)
assert(b1 == 0xCAFEBABE and b2 == 0x0102030405060708)
record("pack_unpack", string.format("len=%d:%X:%X", #blob, b1, b2))

-- 9. pcall / xpcall error handling
local ok_err, msg_err = pcall(function() error("boom_42", 0) end)
assert(not ok_err and msg_err == "boom_42")
local ok_xp, res_xp = xpcall(function() error("xp_err", 0) end, function(e) return "handled:" .. e end)
assert(not ok_xp and res_xp == "handled:xp_err")
record("pcall", msg_err .. "|" .. res_xp)

for _, line in ipairs(results) do
    print(line)
end
print("LUA_SUITE_OK")
"""


SQLITE_TEST_SQL = """\
PRAGMA foreign_keys = ON;
CREATE TABLE depts (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL UNIQUE
);
CREATE TABLE emp (
    id INTEGER PRIMARY KEY,
    dept_id INTEGER NOT NULL REFERENCES depts(id),
    name TEXT NOT NULL,
    salary INTEGER NOT NULL CHECK(salary > 0),
    mgr_id INTEGER
);
CREATE INDEX idx_emp_dept_sal ON emp(dept_id, salary DESC);

CREATE TABLE audit_log (
    seq INTEGER PRIMARY KEY AUTOINCREMENT,
    emp_id INTEGER,
    action TEXT,
    old_sal INTEGER,
    new_sal INTEGER
);

CREATE TRIGGER trg_emp_ins AFTER INSERT ON emp BEGIN
    INSERT INTO audit_log(emp_id, action, old_sal, new_sal)
    VALUES(NEW.id, 'INS', NULL, NEW.salary);
END;

CREATE TRIGGER trg_emp_upd AFTER UPDATE OF salary ON emp BEGIN
    INSERT INTO audit_log(emp_id, action, old_sal, new_sal)
    VALUES(NEW.id, 'UPD', OLD.salary, NEW.salary);
END;

BEGIN;
INSERT INTO depts VALUES (1,'Engineering'),(2,'Research'),(3,'Systems'),(4,'Compilers'),(5,'Security');
WITH RECURSIVE gen(i) AS (
    SELECT 1
    UNION ALL
    SELECT i + 1 FROM gen WHERE i < 400
)
INSERT INTO emp(id, dept_id, name, salary, mgr_id)
SELECT
    i,
    ((i * 7 + 3) % 5) + 1,
    printf('emp_%04d', i),
    50000 + ((i * 131 + 17) % 100) * 1000,
    CASE WHEN i <= 5 THEN NULL ELSE ((i - 1) % 5) + 1 END
FROM gen;
SAVEPOINT sp1;
UPDATE emp SET salary = salary + 5000 WHERE dept_id = 4;
DELETE FROM emp WHERE id = 400;
ROLLBACK TO sp1;
RELEASE sp1;
UPDATE emp SET salary = salary + 2500 WHERE id % 20 = 0;
DELETE FROM emp WHERE id > 380;
COMMIT;

-- Aggregates + JOIN + GROUP BY + HAVING
SELECT d.name, COUNT(e.id), MIN(e.salary), MAX(e.salary), printf('%.2f', AVG(e.salary))
FROM depts d
LEFT JOIN emp e ON e.dept_id = d.id
GROUP BY d.id, d.name
HAVING COUNT(e.id) > 10
ORDER BY d.id;

-- Correlated subquery + EXISTS
SELECT COUNT(*), SUM(salary)
FROM emp e
WHERE salary > (SELECT AVG(salary) FROM emp e2 WHERE e2.dept_id = e.dept_id)
  AND EXISTS (SELECT 1 FROM audit_log a WHERE a.emp_id = e.id AND a.action = 'UPD');

-- Window functions (ROW_NUMBER, RANK, running SUM, LAG/LEAD)
WITH ranked AS (
    SELECT
        dept_id,
        id,
        salary,
        ROW_NUMBER() OVER (PARTITION BY dept_id ORDER BY salary DESC, id ASC) AS rn,
        RANK() OVER (PARTITION BY dept_id ORDER BY salary DESC) AS rk,
        SUM(salary) OVER (PARTITION BY dept_id ORDER BY id ASC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS run_sum,
        COALESCE(LAG(salary) OVER (PARTITION BY dept_id ORDER BY id ASC), -1) AS prev_sal
    FROM emp
)
SELECT dept_id, id, salary, rn, rk, run_sum, prev_sal
FROM ranked
WHERE rn <= 3
ORDER BY dept_id, rn;

-- Recursive CTE: Fibonacci + Org tree depth
WITH RECURSIVE fib(n, a, b) AS (
    SELECT 0, 0, 1
    UNION ALL
    SELECT n + 1, b, a + b FROM fib WHERE n < 25
)
SELECT GROUP_CONCAT(a, ',') FROM fib;

WITH RECURSIVE org(id, depth) AS (
    SELECT id, 0 FROM emp WHERE mgr_id IS NULL
    UNION ALL
    SELECT e.id, o.depth + 1 FROM emp e JOIN org o ON e.mgr_id = o.id
)
SELECT depth, COUNT(*) FROM org GROUP BY depth ORDER BY depth;

-- Built-in functions & audit verification
SELECT action, COUNT(*), COALESCE(SUM(new_sal - COALESCE(old_sal, 0)), 0)
FROM audit_log
GROUP BY action
ORDER BY action;

SELECT printf('%s|%d|%s|%d', upper('gpucc'), abs(-42), hex('AB'), length(replace('a-b-c', '-', '::')));

PRAGMA integrity_check;
PRAGMA foreign_key_check;
SELECT 'SQLITE_SUITE_OK';
"""


MBEDTLS_VERIFY_C = r"""
#include <stdio.h>
#include <stdlib.h>
#include "mbedtls/config.h"
#include "mbedtls/aes.h"
#include "mbedtls/gcm.h"
#include "mbedtls/chacha20.h"
#include "mbedtls/poly1305.h"
#include "mbedtls/chachapoly.h"
#include "mbedtls/sha1.h"
#include "mbedtls/sha256.h"
#include "mbedtls/sha512.h"
#include "mbedtls/md5.h"
#include "mbedtls/base64.h"
#include "mbedtls/bignum.h"
#include "mbedtls/rsa.h"
#include "mbedtls/ecp.h"
#include "mbedtls/ctr_drbg.h"
#include "mbedtls/hmac_drbg.h"
#include "mbedtls/x509.h"

typedef int (*self_test_fn)(int);

struct suite_entry {
    const char *name;
    self_test_fn fn;
};

int main(void) {
    struct suite_entry suites[] = {
        {"aes",       mbedtls_aes_self_test},
        {"gcm",       mbedtls_gcm_self_test},
        {"chacha20",  mbedtls_chacha20_self_test},
        {"poly1305",  mbedtls_poly1305_self_test},
        {"chachapoly",mbedtls_chachapoly_self_test},
        {"md5",       mbedtls_md5_self_test},
        {"sha1",      mbedtls_sha1_self_test},
        {"sha256",    mbedtls_sha256_self_test},
        {"sha512",    mbedtls_sha512_self_test},
        {"base64",    mbedtls_base64_self_test},
        {"mpi",       mbedtls_mpi_self_test},
        {"rsa",       mbedtls_rsa_self_test},
        {"ecp",       mbedtls_ecp_self_test},
        {"ctr_drbg",  mbedtls_ctr_drbg_self_test},
        {"hmac_drbg", mbedtls_hmac_drbg_self_test},
        {"x509",      mbedtls_x509_self_test},
    };
    int n = (int)(sizeof(suites) / sizeof(suites[0]));
    int failures = 0;
    for (int i = 0; i < n; i++) {
        int rc = suites[i].fn(1);
        printf("MBEDTLS_SELF_TEST %-12s %s\n", suites[i].name, rc == 0 ? "PASS" : "FAIL");
        if (rc != 0) failures++;
    }
    if (failures != 0) {
        fprintf(stderr, "mbedTLS self-tests failed: %d/%d\n", failures, n);
        return 1;
    }
    printf("MBEDTLS_SUITE_OK (%d/%d passed)\n", n, n);
    return 0;
}
"""


ZSTD_VERIFY_C = r"""
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include "zstd.h"
#include "xxhash.h"

static uint64_t xorshift64(uint64_t *s) {
    uint64_t x = *s;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *s = x;
    return x;
}

static void fill_payload(int kind, uint8_t *buf, size_t n) {
    uint64_t st = 0x9E3779B97F4A7C15ULL ^ (uint64_t)(kind * 1315423911ULL + n);
    if (kind == 0) {
        /* Repetitive structured text */
        const char *pat = "gpucc-zstd-verification-block-0123456789-ABCDEF!\n";
        size_t plen = strlen(pat);
        for (size_t i = 0; i < n; i++) buf[i] = (uint8_t)pat[(i + (i / 256)) % plen];
    } else if (kind == 1) {
        /* Pseudo-random incompressible bytes */
        for (size_t i = 0; i < n; i++) buf[i] = (uint8_t)(xorshift64(&st) & 0xFF);
    } else if (kind == 2) {
        /* Mixed zero runs + structured binary records */
        for (size_t i = 0; i < n; i++) {
            if ((i & 0xFF) < 96) buf[i] = 0;
            else if ((i & 0x3F) < 32) buf[i] = (uint8_t)((i * 37 + (i >> 6)) & 0xFF);
            else buf[i] = (uint8_t)(xorshift64(&st) & 0x7F);
        }
    } else {
        /* Semi-compressible mixed stream */
        for (size_t i = 0; i < n; i++) {
            buf[i] = (uint8_t)(((i * 13) ^ (i >> 5) ^ (i >> 11)) & 0x3F);
        }
    }
}

static int test_oneshot(const uint8_t *src, size_t n, int level, uint64_t expect_xxh) {
    size_t bound = ZSTD_compressBound(n);
    uint8_t *cbuf = (uint8_t *)malloc(bound + 16);
    uint8_t *dbuf = (uint8_t *)malloc(n + 16);
    if (!cbuf || !dbuf) { fprintf(stderr, "oom\n"); return 1; }

    size_t csz = ZSTD_compress(cbuf, bound, src, n, level);
    if (ZSTD_isError(csz)) {
        fprintf(stderr, "ZSTD_compress err (n=%zu, lvl=%d): %s\n", n, level, ZSTD_getErrorName(csz));
        free(cbuf); free(dbuf); return 1;
    }
    unsigned long long fcs = ZSTD_getFrameContentSize(cbuf, csz);
    if (fcs != (unsigned long long)n) {
        fprintf(stderr, "FrameContentSize mismatch: got %llu expected %zu\n", fcs, n);
        free(cbuf); free(dbuf); return 1;
    }
    size_t dsz = ZSTD_decompress(dbuf, n, cbuf, csz);
    if (ZSTD_isError(dsz) || dsz != n) {
        fprintf(stderr, "ZSTD_decompress err (n=%zu, lvl=%d): %s\n", n, level, ZSTD_getErrorName(dsz));
        free(cbuf); free(dbuf); return 1;
    }
    if (n > 0 && memcmp(src, dbuf, n) != 0) {
        fprintf(stderr, "oneshot memcmp mismatch (n=%zu, lvl=%d)\n", n, level);
        free(cbuf); free(dbuf); return 1;
    }
    uint64_t got_xxh = XXH64(dbuf, n, 0x12345678ULL);
    if (got_xxh != expect_xxh) {
        fprintf(stderr, "oneshot XXH64 mismatch (n=%zu, lvl=%d)\n", n, level);
        free(cbuf); free(dbuf); return 1;
    }
    free(cbuf);
    free(dbuf);
    return 0;
}

static int test_streaming(const uint8_t *src, size_t n, int level, uint64_t expect_xxh) {
    ZSTD_CStream *cs = ZSTD_createCStream();
    ZSTD_DStream *ds = ZSTD_createDStream();
    if (!cs || !ds) return 1;

    size_t init_r = ZSTD_initCStream(cs, level);
    if (ZSTD_isError(init_r)) { ZSTD_freeCStream(cs); ZSTD_freeDStream(ds); return 1; }

    size_t cap = ZSTD_compressBound(n) + 65536;
    uint8_t *cbuf = (uint8_t *)malloc(cap);
    uint8_t *dbuf = (uint8_t *)malloc(n + 65536);
    if (!cbuf || !dbuf) { free(cbuf); free(dbuf); ZSTD_freeCStream(cs); ZSTD_freeDStream(ds); return 1; }

    /* Feed in odd chunk sizes (4099 bytes) */
    size_t cpos = 0;
    size_t ipos = 0;
    while (1) {
        size_t chunk = (n - ipos > 4099) ? 4099 : (n - ipos);
        int last = (ipos + chunk >= n);
        ZSTD_inBuffer zin = { src + ipos, chunk, 0 };
        ZSTD_EndDirective mode = last ? ZSTD_e_end : ZSTD_e_continue;
        int finished = 0;
        do {
            ZSTD_outBuffer zout = { cbuf + cpos, cap - cpos, 0 };
            size_t rem = ZSTD_compressStream2(cs, &zout, &zin, mode);
            if (ZSTD_isError(rem)) {
                fprintf(stderr, "compressStream2 err: %s\n", ZSTD_getErrorName(rem));
                free(cbuf); free(dbuf); ZSTD_freeCStream(cs); ZSTD_freeDStream(ds); return 1;
            }
            cpos += zout.pos;
            finished = last ? (rem == 0) : (zin.pos == zin.size);
        } while (!finished);
        ipos += chunk;
        if (last) break;
    }

    /* Decompress in odd chunk sizes (137 bytes) */
    if (ZSTD_isError(ZSTD_initDStream(ds))) {
        free(cbuf); free(dbuf); ZSTD_freeCStream(cs); ZSTD_freeDStream(ds); return 1;
    }
    size_t dpos = 0;
    size_t rpos = 0;
    size_t last_ret = 1;
    while (rpos < cpos) {
        size_t chunk = (cpos - rpos > 137) ? 137 : (cpos - rpos);
        ZSTD_inBuffer zin = { cbuf + rpos, chunk, 0 };
        while (zin.pos < zin.size) {
            ZSTD_outBuffer zout = { dbuf + dpos, (n + 65536) - dpos, 0 };
            last_ret = ZSTD_decompressStream(ds, &zout, &zin);
            if (ZSTD_isError(last_ret)) {
                fprintf(stderr, "decompressStream err: %s\n", ZSTD_getErrorName(last_ret));
                free(cbuf); free(dbuf); ZSTD_freeCStream(cs); ZSTD_freeDStream(ds); return 1;
            }
            dpos += zout.pos;
        }
        rpos += chunk;
    }

    int fail = 0;
    if (last_ret != 0 || dpos != n) {
        fprintf(stderr, "streaming size/frame mismatch: dpos=%zu n=%zu last_ret=%zu\n", dpos, n, last_ret);
        fail = 1;
    } else if (n > 0 && memcmp(src, dbuf, n) != 0) {
        fprintf(stderr, "streaming memcmp mismatch (n=%zu, lvl=%d)\n", n, level);
        fail = 1;
    } else if (XXH64(dbuf, n, 0x12345678ULL) != expect_xxh) {
        fprintf(stderr, "streaming XXH64 mismatch (n=%zu, lvl=%d)\n", n, level);
        fail = 1;
    }

    free(cbuf);
    free(dbuf);
    ZSTD_freeCStream(cs);
    ZSTD_freeDStream(ds);
    return fail;
}

int main(void) {
    struct case_def { const char *name; int kind; size_t len; } cases[] = {
        {"empty",        0, 0},
        {"tiny_1b",      0, 1},
        {"tiny_13b",     1, 13},
        {"small_255b",   2, 255},
        {"edge_4097b",   3, 4097},
        {"text_64k",     0, 65536},
        {"rand_64k",     1, 65536},
        {"mixed_128k",   2, 131072},
        {"semi_256k",    3, 262144},
    };
    int levels[] = {1, 3, 9, 19};
    int n_cases = (int)(sizeof(cases) / sizeof(cases[0]));
    int n_levels = (int)(sizeof(levels) / sizeof(levels[0]));

    for (int i = 0; i < n_cases; i++) {
        size_t len = cases[i].len;
        uint8_t *buf = (uint8_t *)malloc(len > 0 ? len : 1);
        if (!buf) return 1;
        fill_payload(cases[i].kind, buf, len);
        uint64_t xxh = XXH64(buf, len, 0x12345678ULL);
        for (int j = 0; j < n_levels; j++) {
            int lvl = levels[j];
            if (test_oneshot(buf, len, lvl, xxh) != 0) { free(buf); return 1; }
            if (test_streaming(buf, len, lvl, xxh) != 0) { free(buf); return 1; }
        }
        printf("ZSTD_CASE %-12s len=%-6zu xxh64=%016llx levels=1,3,9,19 PASS\n",
               cases[i].name, len, (unsigned long long)xxh);
        free(buf);
    }
    printf("ZSTD_SUITE_OK (%d cases x %d levels x 2 modes)\n", n_cases, n_levels);
    return 0;
}
"""


def verify_zlib(drv: BenchCompiler, work_dir: str, run_timeout: float) -> Dict[str, Any]:
    zdir = BENCH_DIR / "zlib-1.3.1"
    lib_srcs = sorted([
        f for f in glob.glob(str(zdir / "*.c"))
        if os.path.basename(f) not in ("example.c", "minigzip.c")
    ])
    flags = [f"-I{zdir}", "-DHAVE_UNISTD_H", "-D_LARGEFILE64_SOURCE=1", "-D_POSIX_C_SOURCE=200112L"]

    lib_objs, dt_lib = drv.compile_sources(lib_srcs, os.path.join(work_dir, "lib_objs"), flags)
    libz_a = os.path.join(work_dir, "libz.a")
    drv.archive(lib_objs, libz_a)

    # Build upstream test/example.c and test/minigzip.c with target compiler
    ex_objs, dt_ex = drv.compile_sources(
        [str(zdir / "test" / "example.c")], os.path.join(work_dir, "ex_obj"), flags
    )
    mg_objs, dt_mg = drv.compile_sources(
        [str(zdir / "test" / "minigzip.c")], os.path.join(work_dir, "mg_obj"), flags
    )
    example_bin = os.path.join(work_dir, "example")
    minigzip_bin = os.path.join(work_dir, "minigzip")
    drv.link(ex_objs + [libz_a], example_bin, [])
    drv.link(mg_objs + [libz_a], minigzip_bin, [])

    # 1. Run upstream example self-test inside work_dir (writes foo.gz there)
    rc, out_b, err_b, to, dt_run1 = run_cmd([example_bin], timeout=run_timeout, cwd=work_dir)
    if to:
        raise RuntimeError("RUN_TIMEOUT in zlib example")
    if rc != 0:
        raise RuntimeError(f"RUN_FAIL in zlib example (rc={rc}): {err_b.decode('utf-8','replace')[-400:]}")
    ex_out = out_b.decode("utf-8", errors="replace")

    # 2. Run minigzip compression/decompression roundtrip across levels 1, 6, 9
    payload = bytes(((i * 31 + (i >> 7)) ^ (i & 0x3F)) & 0xFF for i in range(262144))
    payload_sha = hashlib.sha256(payload).hexdigest()
    mg_lines = []
    dt_run2 = 0.0
    for lvl in ("-1", "-6", "-9"):
        rc, gz_b, err_b, to, dt_c = run_cmd(
            [minigzip_bin, lvl, "-c"], timeout=run_timeout, cwd=work_dir, input_bytes=payload
        )
        dt_run2 += dt_c
        if to or rc != 0 or len(gz_b) == 0:
            raise RuntimeError(f"minigzip compress {lvl} failed (rc={rc}, to={to})")
        rc, dec_b, err_b, to, dt_d = run_cmd(
            [minigzip_bin, "-d", "-c"], timeout=run_timeout, cwd=work_dir, input_bytes=gz_b
        )
        dt_run2 += dt_d
        if to or rc != 0:
            raise RuntimeError(f"minigzip decompress {lvl} failed (rc={rc}, to={to})")
        if dec_b != payload:
            raise RuntimeError(f"minigzip roundtrip byte mismatch at {lvl}")
        mg_lines.append(f"minigzip {lvl}: {len(payload)} -> {len(gz_b)} -> {len(dec_b)} sha256={payload_sha[:16]} OK")

    full_out = ex_out.strip() + "\n" + "\n".join(mg_lines) + "\nZLIB_SUITE_OK\n"
    return {
        "compile_s": round(dt_lib + dt_ex + dt_mg, 3),
        "run_s": round(dt_run1 + dt_run2, 3),
        "stdout": full_out,
    }


def verify_lua(drv: BenchCompiler, work_dir: str, run_timeout: float) -> Dict[str, Any]:
    ldir = BENCH_DIR / "lua-5.4.7" / "src"
    srcs = sorted([f for f in glob.glob(str(ldir / "*.c")) if os.path.basename(f) != "luac.c"])
    flags = [f"-I{ldir}", "-DLUA_USE_POSIX"]
    objs, dt_c = drv.compile_sources(srcs, os.path.join(work_dir, "objs"), flags)
    lua_bin = os.path.join(work_dir, "lua")
    drv.link(objs, lua_bin, ["-lm"])

    script_path = os.path.join(work_dir, "test_suite.lua")
    with open(script_path, "w", encoding="utf-8") as f:
        f.write(LUA_TEST_SCRIPT)

    rc, out_b, err_b, to, dt_r = run_cmd([lua_bin, script_path], timeout=run_timeout, cwd=work_dir)
    if to:
        raise RuntimeError("RUN_TIMEOUT in lua suite")
    if rc != 0:
        raise RuntimeError(f"RUN_FAIL in lua suite (rc={rc}): {err_b.decode('utf-8','replace')[-500:]}")
    out_s = out_b.decode("utf-8", errors="replace")
    if "LUA_SUITE_OK" not in out_s:
        raise RuntimeError(f"Missing LUA_SUITE_OK marker: {out_s[-300:]}")
    return {"compile_s": round(dt_c, 3), "run_s": round(dt_r, 3), "stdout": out_s}


def verify_sqlite(drv: BenchCompiler, work_dir: str, run_timeout: float) -> Dict[str, Any]:
    sdir = BENCH_DIR / "sqlite-amalgamation-3470200"
    srcs = [str(sdir / "sqlite3.c"), str(sdir / "shell.c")]
    flags = [
        f"-I{sdir}",
        "-D_GNU_SOURCE",
        "-DSQLITE_THREADSAFE=1",
        "-DSQLITE_OMIT_LOAD_EXTENSION",
    ]
    objs, dt_c = drv.compile_sources(srcs, os.path.join(work_dir, "objs"), flags)
    sql_bin = os.path.join(work_dir, "sqlite3")
    drv.link(objs, sql_bin, ["-lpthread", "-ldl", "-lm"])

    db_path = os.path.join(work_dir, "verify.db")
    rc, out_b, err_b, to, dt_r = run_cmd(
        [sql_bin, "-bail", db_path],
        timeout=run_timeout,
        cwd=work_dir,
        input_bytes=SQLITE_TEST_SQL.encode("utf-8"),
    )
    if to:
        raise RuntimeError("RUN_TIMEOUT in sqlite suite")
    if rc != 0:
        raise RuntimeError(f"RUN_FAIL in sqlite suite (rc={rc}): {err_b.decode('utf-8','replace')[-500:]}")
    out_s = out_b.decode("utf-8", errors="replace")
    if "SQLITE_SUITE_OK" not in out_s or "\nok\n" not in out_s:
        raise RuntimeError(f"Missing SQLITE_SUITE_OK or integrity_check ok: {out_s[-300:]}")
    return {"compile_s": round(dt_c, 3), "run_s": round(dt_r, 3), "stdout": out_s}


def verify_mbedtls(drv: BenchCompiler, work_dir: str, run_timeout: float) -> Dict[str, Any]:
    mdir = BENCH_DIR / "mbedtls-2.28.9"
    lib_srcs = sorted(glob.glob(str(mdir / "library" / "*.c")))
    flags = [f"-I{mdir / 'include'}", f"-I{mdir / 'library'}", "-D_POSIX_C_SOURCE=200112L"]
    lib_objs, dt_lib = drv.compile_sources(lib_srcs, os.path.join(work_dir, "lib_objs"), flags)
    lib_a = os.path.join(work_dir, "libmbedall.a")
    drv.archive(lib_objs, lib_a)

    harness_c = os.path.join(work_dir, "mbedtls_verify.c")
    with open(harness_c, "w", encoding="utf-8") as f:
        f.write(MBEDTLS_VERIFY_C)
    h_objs, dt_h = drv.compile_sources([harness_c], os.path.join(work_dir, "h_obj"), flags)
    exe = os.path.join(work_dir, "mbedtls_verify")
    drv.link(h_objs + [lib_a], exe, [])

    rc, out_b, err_b, to, dt_r = run_cmd([exe], timeout=run_timeout, cwd=work_dir)
    if to:
        raise RuntimeError("RUN_TIMEOUT in mbedtls self-tests")
    if rc != 0:
        raise RuntimeError(
            f"RUN_FAIL in mbedtls self-tests (rc={rc}): "
            f"{(err_b or out_b).decode('utf-8','replace')[-600:]}"
        )
    raw_out = out_b.decode("utf-8", errors="replace")
    if "MBEDTLS_SUITE_OK" not in raw_out:
        raise RuntimeError(f"Missing MBEDTLS_SUITE_OK: {raw_out[-300:]}")
    # Extract deterministic status lines (verbose self-tests are deterministic, summary lines are cleanest)
    summary_lines = [
        line for line in raw_out.splitlines()
        if line.startswith("MBEDTLS_SELF_TEST") or line.startswith("MBEDTLS_SUITE_OK")
    ]
    return {
        "compile_s": round(dt_lib + dt_h, 3),
        "run_s": round(dt_r, 3),
        "stdout": "\n".join(summary_lines) + "\n",
    }


def verify_zstd(drv: BenchCompiler, work_dir: str, run_timeout: float) -> Dict[str, Any]:
    zdir = BENCH_DIR / "zstd-1.5.6"
    lib_srcs = sorted([
        f for f in glob.glob(str(zdir / "lib" / "**" / "*.c"), recursive=True)
        if "/legacy/" not in f
    ])
    flags = [
        f"-I{zdir / 'lib'}",
        f"-I{zdir / 'lib' / 'common'}",
        "-DZSTD_DISABLE_ASM",
        "-DXXH_NAMESPACE=ZSTD_",
    ]
    lib_objs, dt_lib = drv.compile_sources(lib_srcs, os.path.join(work_dir, "lib_objs"), flags)
    lib_a = os.path.join(work_dir, "libzstd.a")
    drv.archive(lib_objs, lib_a)

    harness_c = os.path.join(work_dir, "zstd_verify.c")
    with open(harness_c, "w", encoding="utf-8") as f:
        f.write(ZSTD_VERIFY_C)
    h_objs, dt_h = drv.compile_sources([harness_c], os.path.join(work_dir, "h_obj"), flags)
    exe = os.path.join(work_dir, "zstd_verify")
    drv.link(h_objs + [lib_a], exe, ["-lpthread"])

    rc, out_b, err_b, to, dt_r = run_cmd([exe], timeout=run_timeout, cwd=work_dir)
    if to:
        raise RuntimeError("RUN_TIMEOUT in zstd verification")
    if rc != 0:
        raise RuntimeError(
            f"RUN_FAIL in zstd verification (rc={rc}): "
            f"{(err_b or out_b).decode('utf-8','replace')[-600:]}"
        )
    out_s = out_b.decode("utf-8", errors="replace")
    if "ZSTD_SUITE_OK" not in out_s:
        raise RuntimeError(f"Missing ZSTD_SUITE_OK: {out_s[-300:]}")
    return {"compile_s": round(dt_lib + dt_h, 3), "run_s": round(dt_r, 3), "stdout": out_s}


BENCH_HANDLERS = {
    "zlib": verify_zlib,
    "lua": verify_lua,
    "sqlite": verify_sqlite,
    "mbedtls": verify_mbedtls,
    "zstd": verify_zstd,
}


def run_single_benchmark(
    bench: str,
    drv: BenchCompiler,
    run_timeout: float,
    tag: str = "",
) -> Dict[str, Any]:
    suffix = f"_{tag}" if tag else ""
    work_dir = f"/tmp/gpucc_bench_verify_{bench}_{os.getpid()}{suffix}"
    shutil.rmtree(work_dir, ignore_errors=True)
    os.makedirs(work_dir, exist_ok=True)
    try:
        res = BENCH_HANDLERS[bench](drv, work_dir, run_timeout)
        res["status"] = "PASS"
        res["stdout_sha256"] = hashlib.sha256(res["stdout"].encode("utf-8")).hexdigest()
        return res
    except Exception as e:
        return {"status": "FAIL", "error": str(e)}
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)


def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="Upstream Functional Verification Harness for zlib, lua, sqlite, mbedtls, and zstd."
    )
    p.add_argument(
        "--compiler",
        choices=["gcc", "clang", "gpucc", "gpucc-client"],
        default="gcc",
        help="Target compiler to verify (default: gcc)",
    )
    p.add_argument("--compiler-bin", default=None, help="Explicit path to target compiler binary")
    p.add_argument("--daemon-sock", default=None, help="Unix socket path for gpucc-client")
    p.add_argument("--verify", action="store_true", help="Pass --verify to gpucc/gpucc-client")
    p.add_argument(
        "--bench",
        choices=["all"] + ALL_BENCHES,
        default="all",
        help="Benchmark to run (default: all)",
    )
    p.add_argument(
        "--jobs",
        type=int,
        default=min(32, os.cpu_count() or 8),
        help="Parallelism for multi-TU CPU compilation (default: min(32, cpus))",
    )
    p.add_argument(
        "--compile-timeout", type=float, default=120.0, help="Compile/link timeout in seconds (default: 120)"
    )
    p.add_argument(
        "--run-timeout", type=float, default=60.0, help="Test execution timeout in seconds (default: 60)"
    )
    p.add_argument(
        "--no-compare-gcc",
        action="store_true",
        help="Skip comparing deterministic stdout against gcc golden reference",
    )
    p.add_argument("--json-out", default=None, help="Write JSON summary report to this path")
    return p


def main() -> int:
    args = build_arg_parser().parse_args()
    benches = ALL_BENCHES if args.bench == "all" else [args.bench]
    compare_gcc = (not args.no_compare_gcc) and (args.compiler != "gcc")

    target_drv = BenchCompiler(
        compiler=args.compiler,
        compiler_bin=args.compiler_bin,
        daemon_sock=args.daemon_sock,
        verify=args.verify,
        compile_timeout=args.compile_timeout,
        jobs=args.jobs,
    )
    gcc_drv = (
        BenchCompiler(
            compiler="gcc",
            compiler_bin=None,
            daemon_sock=None,
            verify=False,
            compile_timeout=args.compile_timeout,
            jobs=args.jobs,
        )
        if compare_gcc
        else None
    )

    print(
        f"[run_benchmark_tests] compiler={args.compiler} ({target_drv.compiler_bin}) "
        f"benches={','.join(benches)} compare_gcc={compare_gcc}",
        flush=True,
    )

    t0 = time.perf_counter()
    results: Dict[str, Any] = {}
    pass_count = 0

    try:
        for b in benches:
            res = run_single_benchmark(b, target_drv, args.run_timeout, tag="target")
            if res["status"] == "PASS" and gcc_drv is not None:
                ref = run_single_benchmark(b, gcc_drv, args.run_timeout, tag="gcc_ref")
                if ref["status"] != "PASS":
                    res["status"] = "FAIL"
                    res["error"] = f"gcc golden reference failed: {ref.get('error')}"
                elif res["stdout"] != ref["stdout"]:
                    res["status"] = "FAIL"
                    res["error"] = (
                        f"STDOUT_MISMATCH vs gcc golden "
                        f"(target sha256={res['stdout_sha256'][:16]}, gcc sha256={ref['stdout_sha256'][:16]})"
                    )
                else:
                    res["gcc_golden_match"] = True
                    res["gcc_compile_s"] = ref["compile_s"]
                    res["gcc_run_s"] = ref["run_s"]

            # Keep concise output in JSON summary (truncate huge raw stdout if any)
            entry = {k: v for k, v in res.items() if k != "stdout"}
            if "stdout" in res:
                entry["stdout_lines"] = len(res["stdout"].splitlines())
                entry["stdout_tail"] = res["stdout"].splitlines()[-3:]
            results[b] = entry

            if res["status"] == "PASS":
                pass_count += 1
                match_str = " | gcc_golden=IDENTICAL" if res.get("gcc_golden_match") else ""
                print(
                    f"  [PASS] {b:<8} compile={res['compile_s']:>6.3f}s run={res['run_s']:>6.3f}s "
                    f"sha256={res['stdout_sha256'][:12]}{match_str}",
                    flush=True,
                )
            else:
                print(f"  [FAIL] {b:<8} {res.get('error', '')[:200]}", flush=True)

        wall_s = round(time.perf_counter() - t0, 3)
        summary = {
            "compiler": args.compiler,
            "compiler_bin": target_drv.compiler_bin,
            "compare_gcc": compare_gcc,
            "passed": pass_count,
            "total": len(benches),
            "wall_s": wall_s,
            "benchmarks": results,
        }
        print(
            f"\n[run_benchmark_tests] SUMMARY: {pass_count}/{len(benches)} benchmarks PASSED | wall={wall_s}s",
            flush=True,
        )

        if args.json_out:
            os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
            with open(args.json_out, "w", encoding="utf-8") as jf:
                json.dump(summary, jf, indent=2)

        return 0 if pass_count == len(benches) else 1
    finally:
        target_drv.cleanup()


if __name__ == "__main__":
    sys.exit(main())
