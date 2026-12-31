#!/usr/bin/env python3
"""
Round 3 + Round 4 Final RTX 3090 Benchmark Suite (`gpucc` + zero-CUDA `gpucc-client`).
Measures Cold-Start AND Warm-Daemon gpucc (Arch C/D, --outdir & --emit-archive)
across all 10 real-world targets (single-file -> 1,891-file FFmpeg -> 1,648-file SMP Linux 6.12.6)
vs AMD EPYC 7H12 (31.125 vCPUs) GCC 13.3.0 & Clang 18.1.3, plus live QEMU verification of BOTH kernels.
"""
import glob
import json
import os
import re
import shutil
import subprocess
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BENCH = os.path.join(ROOT, "benchmarks")
GPUCC = os.path.join(ROOT, "build/gpucc")
CLIENT = os.path.join(ROOT, "build/gpucc-client")
RESULTS_DIR = os.path.join(ROOT, "results")
os.makedirs(RESULTS_DIR, exist_ok=True)
SOCK = f"/tmp/gpucc_bench_{os.getuid()}.sock"

FF = f"{BENCH}/ffmpeg-7.1"
LB = "/tmp/linux-boot"
LE = "/tmp/linux-boot-ext"


def load_list(path):
    with open(path) as f:
        return [l.strip() for l in f if l.strip()]


def count_loc(files):
    return sum(sum(1 for _ in open(p, "rb")) for p in files)


def get_meta():
    gpu = subprocess.check_output(
        ["nvidia-smi", "--query-gpu=name,compute_cap,memory.total,driver_version", "--format=csv,noheader"],
        text=True,
    ).strip()
    cpu = ""
    for line in subprocess.check_output(["lscpu"], text=True).splitlines():
        if "Model name:" in line:
            cpu = line.split(":", 1)[1].strip()
            break
    quota = None
    try:
        q = int(open("/sys/fs/cgroup/cpu/cpu.cfs_quota_us").read().strip())
        p = int(open("/sys/fs/cgroup/cpu/cpu.cfs_period_us").read().strip())
        if q > 0 and p > 0:
            quota = round(q / p, 3)
    except Exception:
        pass
    return {
        "gpu": gpu,
        "cpu": cpu,
        "logical_cpus": os.cpu_count(),
        "cgroup_vcpus": quota,
        "gcc": subprocess.check_output(["gcc", "--version"], text=True).splitlines()[0],
        "clang": subprocess.check_output(["clang", "--version"], text=True).splitlines()[0],
        "nvcc": [l for l in subprocess.check_output(["nvcc", "--version"], text=True).splitlines() if "release" in l][0],
        "commit": subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, text=True).strip(),
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }


def parse_gpu_profile(out_text):
    res = {}
    m = re.search(
        r"Arch=(\w+) TUs=(\d+) Waves=(\d+) Funcs=(\d+) Tokens=(\d+) PP=([\d.]+)MB Code=([\d.]+)KB",
        out_text,
    )
    if m:
        res["arch"] = m.group(1)
        res["tus"] = int(m.group(2))
        res["waves"] = int(m.group(3))
        res["funcs"] = int(m.group(4))
        res["tokens"] = int(m.group(5))
        res["pp_mb"] = float(m.group(6))
        res["code_kb"] = float(m.group(7))
    for k, v in re.findall(r"([A-Za-z0-9_+()]+)=([\d.]+)ms", out_text):
        res[k] = float(v)
    return res


PROJECTS = {
    "single_c99": {
        "label": "Single File (c99_torture.c)",
        "files": [f"{ROOT}/tests/c99_torture.c"],
        "gpu_flags": [],
        "batch_size": 16,
        "cwd": ROOT,
    },
    "zlib": {
        "label": "zlib 1.3.1",
        "files": sorted([f for f in glob.glob(f"{BENCH}/zlib-1.3.1/*.c") if os.path.basename(f) not in ("example.c", "minigzip.c")]),
        "gpu_flags": [f"-I{BENCH}/zlib-1.3.1", "-DHAVE_UNISTD_H", "-D_LARGEFILE64_SOURCE=1"],
        "batch_size": 96,
        "cwd": ROOT,
    },
    "lua": {
        "label": "Lua 5.4.7",
        "files": sorted([f for f in glob.glob(f"{BENCH}/lua-5.4.7/src/*.c") if os.path.basename(f) != "luac.c"]),
        "gpu_flags": [f"-I{BENCH}/lua-5.4.7/src", "-DLUA_USE_POSIX"],
        "batch_size": 96,
        "cwd": ROOT,
    },
    "zstd": {
        "label": "zstd 1.5.6",
        "files": sorted([f for f in glob.glob(f"{BENCH}/zstd-1.5.6/lib/**/*.c", recursive=True) if "/legacy/" not in f]),
        "gpu_flags": [f"-I{BENCH}/zstd-1.5.6/lib", f"-I{BENCH}/zstd-1.5.6/lib/common", "-DZSTD_DISABLE_ASM", "-DXXH_NAMESPACE=ZSTD_"],
        "batch_size": 96,
        "cwd": ROOT,
    },
    "mbedtls": {
        "label": "mbedTLS 2.28.9",
        "files": sorted(glob.glob(f"{BENCH}/mbedtls-2.28.9/library/*.c")),
        "gpu_flags": [f"-I{BENCH}/mbedtls-2.28.9/include", f"-I{BENCH}/mbedtls-2.28.9/library", "-D_POSIX_C_SOURCE=200112L"],
        "batch_size": 128,
        "cwd": ROOT,
    },
    "sqlite": {
        "label": "SQLite 3.47 (amalgamation)",
        "files": [f"{BENCH}/sqlite-amalgamation-3470200/sqlite3.c", f"{BENCH}/sqlite-amalgamation-3470200/shell.c"],
        "gpu_flags": [f"-I{BENCH}/sqlite-amalgamation-3470200", "-D_GNU_SOURCE", "-DSQLITE_THREADSAFE=1", "-DSQLITE_OMIT_LOAD_EXTENSION"],
        "batch_size": 96,
        "cwd": ROOT,
    },
    "ffmpeg_util_sws": {
        "label": "FFmpeg 7.1 (libavutil+libswscale)",
        "files": load_list("/tmp/ff_util_sws.txt"),
        "gpu_flags": [
            f"-I{FF}", f"-I{FF}/libavutil", f"-I{FF}/libswscale",
            "-DHAVE_AV_CONFIG_H", "-DBUILDING_avutil", "-DBUILDING_swscale",
            "-D_ISOC99_SOURCE", "-D_FILE_OFFSET_BITS=64", "-D_LARGEFILE_SOURCE",
            "-D_POSIX_C_SOURCE=200112", "-D_XOPEN_SOURCE=600",
        ],
        "batch_size": 128,
        "cwd": ROOT,
    },
    "ffmpeg_full": {
        "label": "FFmpeg 7.1 (FULL pure-C99)",
        "files": load_list("/tmp/flist_ffmpeg_full.txt"),
        "gpu_flags": [
            f"-I{FF}", f"-I{FF}/compat/atomics/gcc", f"-I{FF}/libavutil", f"-I{FF}/libavcodec",
            f"-I{FF}/libavformat", f"-I{FF}/libavfilter", f"-I{FF}/libswscale", f"-I{FF}/libswresample",
            "-DHAVE_AV_CONFIG_H", "-D_ISOC99_SOURCE", "-D_FILE_OFFSET_BITS=64",
            "-D_LARGEFILE_SOURCE", "-D_POSIX_C_SOURCE=200112", "-D_XOPEN_SOURCE=600", "-DPIC",
        ],
        "batch_size": 1920,
        "cwd": ROOT,
    },
    "linux_boot_695": {
        "label": "Linux 6.12.6 Bootable UP vmlinux (695/695 C, QEMU-booted)",
        "files": load_list("/tmp/linux_boot_all_cfiles.txt"),
        "gpu_flags": [
            "-mcmodel=kernel", "-mno-sse", "-mno-mmx", "-mno-red-zone",
            "-funsigned-char", "-nostdinc", "-std=gnu11",
            f"-I{LB}/arch/x86/include", f"-I{LB}/arch/x86/include/generated", f"-I{LB}/include",
            f"-I{LB}/arch/x86/include/uapi", f"-I{LB}/arch/x86/include/generated/uapi",
            f"-I{LB}/include/uapi", f"-I{LB}/include/generated/uapi",
            "-include", f"{LB}/include/linux/compiler-version.h",
            "-include", f"{LB}/include/linux/kconfig.h",
            "-include", f"{LB}/include/linux/compiler_types.h",
            "-include", f"{LB}/include/generated/utsversion.h",
            "-D__KERNEL__", "-D__GNUC__=13",
            '-DKBUILD_MODFILE="linux/core"', '-DKBUILD_BASENAME="core"', '-DKBUILD_MODNAME="core"',
        ],
        "batch_size": 700,
        "cwd": LB,
    },
    "linux_boot_ext_1648": {
        "label": "Expanded Linux 6.12.6 Bootable SMP vmlinux (1,648/1,648 C, QEMU -smp 2)",
        "files": load_list("/tmp/linux_boot_ext_cfiles.txt"),
        "gpu_flags": [
            "-mcmodel=kernel", "-mno-sse", "-mno-red-zone", "-funsigned-char", "-nostdinc",
            f"-I{LE}/arch/x86/include", f"-I{LE}/arch/x86/include/generated", f"-I{LE}/include",
            f"-I{LE}/arch/x86/include/uapi", f"-I{LE}/arch/x86/include/generated/uapi",
            f"-I{LE}/include/uapi", f"-I{LE}/include/generated/uapi",
            f"-I{LE}/drivers/acpi/acpica", f"-I{LE}/lib/zstd", f"-I{LE}/lib/zstd/common",
            "-include", f"{LE}/include/linux/compiler-version.h",
            "-include", f"{LE}/include/linux/kconfig.h",
            "-include", f"{LE}/include/linux/compiler_types.h",
            "-include", f"{LE}/include/generated/utsversion.h",
            "-D__KERNEL__", "-D__GNUC__=13", "-D__GNUC_MINOR__=3", "-D__GNUC_PATCHLEVEL__=0", "-DBUILDING_ACPICA",
            "-DKBUILD_MODFILE=__GPUCC_STEM__", "-DKBUILD_BASENAME=__GPUCC_STEM__", "-DKBUILD_MODNAME=__GPUCC_STEM__",
        ],
        "batch_size": 1500,
        "cwd": LE,
    },
}


def run_gpu(proj_key, arch="D", daemon=False, archive=False, keep_dir=None, repeats=2):
    p = PROJECTS[proj_key]
    flist = f"/tmp/br4_flist_{proj_key}.txt"
    with open(flist, "w") as f:
        for path in p["files"]:
            f.write(path + "\n")
    out_dir = keep_dir or f"/tmp/br4_out_{proj_key}_{arch}"
    ar_path = f"/tmp/br4_ar_{proj_key}_{arch}.a"
    if daemon:
        base_cmd = [CLIENT, "--daemon-sock", SOCK]
    else:
        base_cmd = [GPUCC]
    base_cmd += [f"--arch={arch}", "--profile", "--batch-size", str(p["batch_size"])]
    if archive:
        base_cmd += ["--emit-archive", ar_path]
    else:
        base_cmd += ["--outdir", out_dir]
    base_cmd += p["gpu_flags"] + [f"@{flist}"]

    total_runs = repeats + (1 if daemon else 0)
    best = None
    for idx in range(total_runs):
        if archive:
            if os.path.exists(ar_path):
                os.remove(ar_path)
        else:
            shutil.rmtree(out_dir, ignore_errors=True)
            os.makedirs(out_dir, exist_ok=True)
        t0 = time.perf_counter()
        r = subprocess.run(base_cmd, cwd=p["cwd"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        dt = time.perf_counter() - t0
        if r.returncode != 0:
            raise RuntimeError(f"FAILED {proj_key} arch={arch} daemon={daemon}: {r.stderr[-400:]}\n{r.stdout[-400:]}")
        if daemon and idx == 0:
            continue
        prof = parse_gpu_profile(r.stdout)
        prof["proc_wall_s"] = round(dt, 4)
        if best is None or prof.get("Wall_Total", 1e9) < best.get("Wall_Total", 1e9):
            best = prof
    if archive and os.path.exists(ar_path):
        os.remove(ar_path)
    if not keep_dir and os.path.exists(out_dir):
        shutil.rmtree(out_dir, ignore_errors=True)
    return best


def stop_daemon():
    subprocess.run([CLIENT, "--daemon-stop", "--daemon-sock", SOCK], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.5)


def pch_ms(g):
    for k, v in g.items():
        if k.startswith("PCH("):
            return v
    return 0.0


def main():
    prev_cpu_map = {}
    for prev_name in ("benchmarks_rtx3090.json", "benchmarks_rtx3090_v2.json"):
        prev_path = os.path.join(RESULTS_DIR, prev_name)
        if os.path.exists(prev_path):
            prev = json.load(open(prev_path))
            for k, v in prev.get("projects", {}).items():
                if v.get("cpu"):
                    prev_cpu_map[k] = v["cpu"]

    out_json = os.path.join(RESULTS_DIR, "benchmarks_rtx3090_v3.json")
    results = {"meta": get_meta(), "projects": {}}
    print("META:", json.dumps(results["meta"], indent=2), flush=True)

    stop_daemon()

    # 1. Single-file c99_torture.c
    p = PROJECTS["single_c99"]
    entry = {"label": p["label"], "files": 1, "loc": count_loc(p["files"]), "gpu": {}, "cpu": prev_cpu_map.get("single_c99", {})}
    entry["gpu"]["D_cold"] = run_gpu("single_c99", "D", daemon=False, repeats=2)
    entry["gpu"]["D_daemon"] = run_gpu("single_c99", "D", daemon=True, repeats=3)
    results["projects"]["single_c99"] = entry
    print(f"[single_c99] Cold={entry['gpu']['D_cold']['Wall_Total']:.1f}ms (proc={entry['gpu']['D_cold']['proc_wall_s']*1000:.1f}ms) | "
          f"Daemon={entry['gpu']['D_daemon']['Wall_Total']:.1f}ms (proc={entry['gpu']['D_daemon']['proc_wall_s']*1000:.1f}ms, GPU={entry['gpu']['D_daemon']['GPU_Total']:.1f}ms)", flush=True)

    # 2. Mid-scale 5 + ffmpeg_util_sws
    for key in ["zlib", "lua", "zstd", "mbedtls", "sqlite", "ffmpeg_util_sws"]:
        p = PROJECTS[key]
        entry = {"label": p["label"], "files": len(p["files"]), "loc": count_loc(p["files"]), "gpu": {}, "cpu": prev_cpu_map.get(key, {})}
        entry["gpu"]["C_cold"]   = run_gpu(key, "C", daemon=False, repeats=2)
        entry["gpu"]["D_cold"]   = run_gpu(key, "D", daemon=False, repeats=2)
        entry["gpu"]["C_daemon"] = run_gpu(key, "C", daemon=True, repeats=2)
        entry["gpu"]["D_daemon"] = run_gpu(key, "D", daemon=True, repeats=2)
        results["projects"][key] = entry
        dd = entry["gpu"]["D_daemon"]
        dc = entry["gpu"]["D_cold"]
        print(f"[{p['label']}] Cold D: Wall={dc['Wall_Total']:.1f}ms GPU={dc['GPU_Total']:.1f}ms (proc={dc['proc_wall_s']*1000:.1f}ms) | "
              f"Daemon D: Wall={dd['Wall_Total']:.1f}ms GPU={dd['GPU_Total']:.1f}ms (proc={dd['proc_wall_s']*1000:.1f}ms)", flush=True)

    # 3. FFmpeg 7.1 FULL (1,891 files)
    stop_daemon()
    p = PROJECTS["ffmpeg_full"]
    entry = {"label": p["label"], "files": len(p["files"]), "loc": count_loc(p["files"]), "gpu": {}, "cpu": prev_cpu_map.get("ffmpeg_full", {})}
    entry["gpu"]["D_cold_outdir"]    = run_gpu("ffmpeg_full", "D", daemon=False, archive=False, repeats=2)
    entry["gpu"]["D_cold_archive"]   = run_gpu("ffmpeg_full", "D", daemon=False, archive=True,  repeats=2)
    entry["gpu"]["D_daemon_outdir"]  = run_gpu("ffmpeg_full", "D", daemon=True,  archive=False, repeats=3)
    entry["gpu"]["D_daemon_archive"] = run_gpu("ffmpeg_full", "D", daemon=True,  archive=True,  repeats=3)
    results["projects"]["ffmpeg_full"] = entry
    for mode in ["D_cold_outdir", "D_cold_archive", "D_daemon_outdir", "D_daemon_archive"]:
        g = entry["gpu"][mode]
        print(f"[FFmpeg 1891 {mode}] Wall={g['Wall_Total']:.1f}ms GPU={g['GPU_Total']:.1f}ms proc={g['proc_wall_s']*1000:.1f}ms | VFS={g.get('HostVFS+H2D',0):.1f} PCH={pch_ms(g):.1f} PP={g.get('PP',0):.1f} Decl={g.get('Decl',0):.1f} ParseIR={g.get('ParseIR',0):.1f} ELF={g.get('ELF',0):.2f} Disk={g.get('Disk',0):.1f}", flush=True)

    # 4. Linux 695 UP (1-wave --batch-size 700 + live QEMU boot!)
    stop_daemon()
    p = PROJECTS["linux_boot_695"]
    entry = {"label": p["label"], "files": len(p["files"]), "loc": count_loc(p["files"]), "gpu": {}, "cpu": prev_cpu_map.get("linux_boot_695", {})}
    keep695 = "/tmp/br4_lin695_obj"
    entry["gpu"]["D_cold_outdir"]    = run_gpu("linux_boot_695", "D", daemon=False, archive=False, repeats=2)
    entry["gpu"]["D_daemon_outdir"]  = run_gpu("linux_boot_695", "D", daemon=True,  archive=False, keep_dir=keep695, repeats=3)
    entry["gpu"]["D_daemon_archive"] = run_gpu("linux_boot_695", "D", daemon=True,  archive=True,  repeats=3)
    qr = subprocess.run(["python3", "/tmp/swap_and_boot.py", "--outdir", keep695, "--prefixes", "ALL", "--timeout", "15"],
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    entry["qemu_boot"] = {"ok": ("Result: OK" in qr.stdout), "tail": qr.stdout.strip().splitlines()[-6:]}
    shutil.rmtree(keep695, ignore_errors=True)
    results["projects"]["linux_boot_695"] = entry
    for mode in ["D_cold_outdir", "D_daemon_outdir", "D_daemon_archive"]:
        g = entry["gpu"][mode]
        print(f"[Linux 695 {mode}] Wall={g['Wall_Total']:.1f}ms GPU={g['GPU_Total']:.1f}ms proc={g['proc_wall_s']*1000:.1f}ms | VFS={g.get('HostVFS+H2D',0):.1f} PCH={pch_ms(g):.1f} PP={g.get('PP',0):.1f} Decl={g.get('Decl',0):.1f} ParseIR={g.get('ParseIR',0):.1f} ELF={g.get('ELF',0):.2f} Disk={g.get('Disk',0):.1f}", flush=True)
    print(f"  Linux 695 QEMU Boot: ok={entry['qemu_boot']['ok']}", flush=True)

    # 5. Expanded Linux 1,648 SMP (3-wave --batch-size 600 + live QEMU -smp 2 boot!)
    stop_daemon()
    p = PROJECTS["linux_boot_ext_1648"]
    entry = {"label": p["label"], "files": len(p["files"]), "loc": count_loc(p["files"]), "gpu": {}, "cpu": prev_cpu_map.get("linux_boot_ext_1648", {})}
    keep1648 = "/tmp/br4_lin1648_obj"
    entry["gpu"]["D_cold_outdir"]    = run_gpu("linux_boot_ext_1648", "D", daemon=False, archive=False, repeats=2)
    entry["gpu"]["D_daemon_outdir"]  = run_gpu("linux_boot_ext_1648", "D", daemon=True,  archive=False, keep_dir=keep1648, repeats=3)
    entry["gpu"]["D_daemon_archive"] = run_gpu("linux_boot_ext_1648", "D", daemon=True,  archive=True,  repeats=3)
    qr2 = subprocess.run(["python3", "/tmp/swap_and_boot_ext.py", "--outdir", keep1648, "--prefixes", "ALL", "--timeout", "45"],
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    entry["qemu_boot"] = {"ok": ("Result: OK" in qr2.stdout), "tail": qr2.stdout.strip().splitlines()[-12:]}
    shutil.rmtree(keep1648, ignore_errors=True)
    results["projects"]["linux_boot_ext_1648"] = entry
    for mode in ["D_cold_outdir", "D_daemon_outdir", "D_daemon_archive"]:
        g = entry["gpu"][mode]
        print(f"[Linux 1648 SMP {mode}] Wall={g['Wall_Total']:.1f}ms GPU={g['GPU_Total']:.1f}ms proc={g['proc_wall_s']*1000:.1f}ms | VFS={g.get('HostVFS+H2D',0):.1f} PCH={pch_ms(g):.1f} PP={g.get('PP',0):.1f} Decl={g.get('Decl',0):.1f} ParseIR={g.get('ParseIR',0):.1f} ELF={g.get('ELF',0):.2f} Disk={g.get('Disk',0):.1f}", flush=True)
    print(f"  Linux 1648 SMP QEMU Boot: ok={entry['qemu_boot']['ok']}", flush=True)

    stop_daemon()
    with open(out_json, "w") as f:
        json.dump(results, f, indent=2)
    print(f"\nSAVED ALL FINAL BENCHMARKS TO {out_json}!", flush=True)


if __name__ == "__main__":
    main()
