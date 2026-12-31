#!/usr/bin/env bash
# Shared configuration and helpers for the side-by-side GCC vs gpucc Linux 6.12.6 SMP demo.
# GCC operates strictly inside ./demo/gcc-linux and gpucc strictly inside ./demo/gpucc-linux
# so both can compile, clean, link, and boot concurrently with zero shared files or locks.

set -euo pipefail

DEMO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${DEMO_DIR}/.." && pwd)"

GPUCC="${REPO_ROOT}/build/gpucc"
GPUCC_CLIENT="${REPO_ROOT}/build/gpucc-client"

# Source templates (never modified by demo scripts!)
SRC_LINUX_EXT_DIR="${SRC_LINUX_EXT_DIR:-/tmp/linux-boot-ext}"
SRC_LINUX_EXT_REF="${SRC_LINUX_EXT_REF:-/tmp/linux-boot-ext-gcc-ref}"
SRC_LINUX_EXT_CFILES="${SRC_LINUX_EXT_CFILES:-/tmp/linux_boot_ext_cfiles.txt}"
SRC_INITRAMFS_EXT="${SRC_INITRAMFS_EXT:-/tmp/initramfs_ext.cpio.gz}"

# Isolated side-by-side folders inside ./demo/
GCC_LINUX_DIR="${DEMO_DIR}/gcc-linux"
GPUCC_LINUX_DIR="${DEMO_DIR}/gpucc-linux"
DEMO_WORK="${DEMO_DIR}/work"

GCC_OUT="${DEMO_WORK}/gcc_objs"
GCC_CFILES="${DEMO_WORK}/gcc_cfiles.txt"
GCC_TIME_FILE="${DEMO_WORK}/gcc_time_s.txt"

GPUCC_OUT="${DEMO_WORK}/gpucc_objs"
GPUCC_REF_DIR="${DEMO_WORK}/gpucc_ref"
GPUCC_CFILES="${DEMO_WORK}/gpucc_cfiles.txt"
INITRAMFS_EXT="${DEMO_WORK}/initramfs_ext.cpio.gz"
DAEMON_SOCK="${DEMO_WORK}/gpucc_demo.sock"
GPUCC_COLD_TIME_FILE="${DEMO_WORK}/gpucc_cold_time_s.txt"
GPUCC_WARM_TIME_FILE="${DEMO_WORK}/gpucc_warm_time_s.txt"
LINK_BOOT_PY="${DEMO_DIR}/link_and_boot_gpucc.py"

# Colors (disabled cleanly if not a TTY)
if [ -t 1 ]; then
    C_BOLD="\033[1m"
    C_CYAN="\033[1;36m"
    C_GREEN="\033[1;32m"
    C_YELLOW="\033[1;33m"
    C_DIM="\033[2m"
    C_RESET="\033[0m"
else
    C_BOLD="" C_CYAN="" C_GREEN="" C_YELLOW="" C_DIM="" C_RESET=""
fi

banner() {
    echo ""
    echo -e "${C_CYAN}========================================================================${C_RESET}"
    echo -e "${C_BOLD}  $1${C_RESET}"
    echo -e "${C_CYAN}========================================================================${C_RESET}"
}

check_gcc_side() {
    if [ ! -d "$GCC_LINUX_DIR" ] || [ ! -f "$GCC_CFILES" ]; then
        echo "ERROR: GCC demo folder not initialized (${GCC_LINUX_DIR}). Run ./demo/setup_side_by_side.sh first!" >&2
        exit 1
    fi
    mkdir -p "$DEMO_WORK"
}

check_gpucc_side() {
    local missing=0
    for p in "$GPUCC" "$GPUCC_CLIENT" "$GPUCC_LINUX_DIR" "$GPUCC_REF_DIR" "$GPUCC_CFILES" "$INITRAMFS_EXT" "$LINK_BOOT_PY"; do
        if [ ! -e "$p" ]; then
            echo "ERROR: Missing gpucc demo asset: $p (run ./demo/setup_side_by_side.sh)" >&2
            missing=1
        fi
    done
    if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
        echo "ERROR: qemu-system-x86_64 not found in PATH" >&2
        missing=1
    fi
    [ "$missing" -eq 0 ] || exit 1
    mkdir -p "$DEMO_WORK"
}

check_prereqs() {
    check_gcc_side
    check_gpucc_side
}

GPUCC_LINUX_FLAGS=(
    --arch=D
    --profile
    --batch-size 1500
    -mcmodel=kernel
    -mno-sse
    -mno-red-zone
    -funsigned-char
    -nostdinc
    "-I${GPUCC_LINUX_DIR}/arch/x86/include"
    "-I${GPUCC_LINUX_DIR}/arch/x86/include/generated"
    "-I${GPUCC_LINUX_DIR}/include"
    "-I${GPUCC_LINUX_DIR}/arch/x86/include/uapi"
    "-I${GPUCC_LINUX_DIR}/arch/x86/include/generated/uapi"
    "-I${GPUCC_LINUX_DIR}/include/uapi"
    "-I${GPUCC_LINUX_DIR}/include/generated/uapi"
    "-I${GPUCC_LINUX_DIR}/drivers/acpi/acpica"
    "-I${GPUCC_LINUX_DIR}/lib/zstd"
    "-I${GPUCC_LINUX_DIR}/lib/zstd/common"
    -include "${GPUCC_LINUX_DIR}/include/linux/compiler-version.h"
    -include "${GPUCC_LINUX_DIR}/include/linux/kconfig.h"
    -include "${GPUCC_LINUX_DIR}/include/linux/compiler_types.h"
    -include "${GPUCC_LINUX_DIR}/include/generated/utsversion.h"
    -D__KERNEL__
    -D__GNUC__=13
    -D__GNUC_MINOR__=3
    -D__GNUC_PATCHLEVEL__=0
    -DBUILDING_ACPICA
    -DKBUILD_MODFILE=__GPUCC_STEM__
    -DKBUILD_BASENAME=__GPUCC_STEM__
    -DKBUILD_MODNAME=__GPUCC_STEM__
)
