#!/usr/bin/env bash
# Builds and runs the self-checking software tests on the whole CPU (tb_cpu_prog):
#   sw/tests/isa/*.S   assembly tests, one instruction group each
#   sw/tests/c/*.c     C tests (startup: sw/lib/crt0.S, layout: sw/lib/link.ld)
#
# Pass/fail protocol: the program leaves 0x600D (24589) in a0 and halts.
# On failure a0 holds the failing check number (assembly) or source line (C).
#
# Markers in a test source (one per line, anywhere in the file):
#   wren-test: no-host        C test that cannot run on the host (inline CSR asm, MMIO)
#   wren-test: expect=host    expected value is what a host build returns (instead of 0x600D)
#   wren-test: expect=<n>     fixed expected value
#
# Usage: scripts/sw_tests.sh [name-filter ...]     e.g. scripts/sw_tests.sh alu crc
# Environment:
#   MEM_WORDS=8192   RAM size in 32-bit words
#   OPT=-O1          C optimisation level (try -O2, -Os)
#   HOST_CHECK=1     build and run each C test on the host first (catches broken tests)
#   MAX_CYCLES=2000000
#   KEEP_GOING=1     continue after a failure (0: stop at the first one)
#   CROSS=riscv64-elf-
set -uo pipefail
cd "$(dirname "$0")/.."

MEM_WORDS="${MEM_WORDS:-8192}"
OPT="${OPT:--O1}"
HOST_CHECK="${HOST_CHECK:-1}"
MAX_CYCLES="${MAX_CYCLES:-2000000}"
KEEP_GOING="${KEEP_GOING:-1}"
OUT=build/sw_tests
WORK="$OUT/ghdl"
PASS_CODE=24589
MEM_BYTES=$((MEM_WORDS * 4))

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
die()   { red "ERROR: $*"; exit 1; }

CROSS="${CROSS:-}"
if [ -z "$CROSS" ]; then
    for p in riscv64-elf- riscv64-unknown-elf- riscv32-unknown-elf- riscv32-elf-; do
        if command -v "${p}gcc" >/dev/null 2>&1; then CROSS="$p"; break; fi
    done
fi
[ -n "$CROSS" ] || die "no RISC-V cross compiler found (set CROSS=prefix-)"
command -v ghdl >/dev/null 2>&1 || die "ghdl not found"

ARCH=(-march=rv32i_zicsr -mabi=ilp32)
EXTRA=()
if "${CROSS}gcc" -fno-optimize-crc -x c -c /dev/null -o /dev/null 2>/dev/null; then
    EXTRA+=(-fno-optimize-crc)
fi
COMMON=("${ARCH[@]}" "${EXTRA[@]}" -ffreestanding -fno-builtin -fno-jump-tables -fno-strict-aliasing
        -fno-tree-loop-distribute-patterns -nostdlib -nostartfiles -Wall -Wextra -Isw/include
        -T sw/lib/link.ld -Wl,--defsym=__ram_size="$MEM_BYTES")
ALLOWED=" add sub sll slt sltu xor srl sra or and addi slti sltiu xori ori andi slli srli srai
          lb lh lw lbu lhu sb sh sw beq bne blt bge bltu bgeu jal jalr lui auipc
          csrrw csrrs csrrc csrrwi csrrsi csrrci mret "

marker() { grep -oE "wren-test: *$1" "$2" | head -1; }

# build <src> <name>: writes $OUT/<name>.{elf,dis,hex}; prints nothing on success
build() {
    local src=$1 name=$2 log="$OUT/$2.build.log"
    case "$src" in
        *.S) "${CROSS}gcc" "${COMMON[@]}" -o "$OUT/$name.elf" "$src" > "$log" 2>&1 ;;
        *.c) "${CROSS}gcc" "${COMMON[@]}" "$OPT" -o "$OUT/$name.elf" sw/lib/crt0.S sw/lib/mem.c "$src" -lgcc \
                 > "$log" 2>&1 ;;
    esac || { echo "build failed (log: $log)"; return 1; }
    "${CROSS}objdump" -d -M no-aliases "$OUT/$name.elf" > "$OUT/$name.dis"
    local m bad=""
    for m in $(awk -F'\t' 'NF >= 3 && $1 ~ /^ *[0-9a-f]+:$/ { split($3, a, " "); print a[1] }' "$OUT/$name.dis" | sort -u); do
        case "$ALLOWED" in *[[:space:]]"$m"[[:space:]]*) ;; *) bad="$bad $m" ;; esac
    done
    [ -z "$bad" ] || { echo "unsupported instructions:$bad (see $OUT/$name.dis)"; return 1; }
    "${CROSS}objcopy" -O binary -R .bss -R .sbss "$OUT/$name.elf" "$OUT/$name.bin"
    truncate -s %4 "$OUT/$name.bin"
    od -An -v -tx4 -w4 "$OUT/$name.bin" | tr -d ' ' > "$OUT/$name.hex"
}

# host_result <src> <name>: prints what main() returns on the host
host_result() {
    local src=$1 name=$2
    printf '#undef main\n#include <stdio.h>\nint wren_main(void);\nint main(void) { printf("%%d\\n", wren_main()); return 0; }\n' \
        > "$OUT/host_main.c"
    cc -O1 -w -Isw/include -Dmain=wren_main -o "$OUT/${name}_host" "$src" "$OUT/host_main.c" \
        > "$OUT/$name.host.log" 2>&1 || { echo "host build failed (log: $OUT/$name.host.log)" >&2; return 1; }
    "$OUT/${name}_host"
}

explain() {
    local src=$1 got=$2
    case "$src" in
        *.S) echo "check $got failed" ;;
        *.c) echo "CHECK at $src:$got failed" ;;
    esac
}

mkdir -p "$OUT"
rm -rf "$WORK" && mkdir -p "$WORK"
ghdl -i --std=08 --workdir="$WORK" rtl/*/*.vhd tb/cpu/tb_cpu.vhd
ghdl -m --std=08 --workdir="$WORK" tb_cpu_prog > "$OUT/make.log" 2>&1 || { cat "$OUT/make.log"; die "elaboration failed"; }

pass=0; fail=0; failed=()
for src in sw/tests/isa/*.S sw/tests/c/*.c; do
    [ -f "$src" ] || continue
    dir=$(basename "$(dirname "$src")")
    name="${dir}_$(basename "${src%.*}")"
    if [ $# -gt 0 ]; then
        hit=0
        for f in "$@"; do [[ "$name" == *"$f"* ]] && hit=1; done
        [ "$hit" = 1 ] || continue
    fi

    reason=""
    expected=$PASS_CODE
    exp_marker=$(marker '(expect=host|expect=[0-9a-fx]+)' "$src")
    if ! msg=$(build "$src" "$name"); then
        reason="$msg"
    elif [[ "$src" == *.c ]] && [ -z "$(marker 'no-host' "$src")" ] \
            && { [ "$HOST_CHECK" = 1 ] || [[ "$exp_marker" == *host ]]; }; then
        if ! host=$(host_result "$src" "$name"); then
            reason="host build failed (log: $OUT/$name.host.log)"
        elif [[ "$exp_marker" == *host ]]; then
            expected=$host
        elif [ "$host" != "$PASS_CODE" ]; then
            reason="test is broken: on the host it returns $host ($(explain "$src" "$host"))"
        fi
    fi
    if [ -z "$reason" ] && [[ "$exp_marker" =~ expect=([0-9a-fx]+) ]]; then
        expected=$((BASH_REMATCH[1]))
    fi

    if [ -z "$reason" ]; then
        log="$OUT/$name.log"
        if timeout 600 nice -n 19 ghdl -r --std=08 --workdir="$WORK" tb_cpu_prog \
                -gPROG="$OUT/$name.hex" -gEXPECTED="$expected" -gMEM_DEPTH="$MEM_WORDS" -gMAX_CYCLES="$MAX_CYCLES" \
                --ieee-asserts=disable-at-0 --assert-level=error > "$log" 2>&1; then
            cycles=$(grep -oE 'after [0-9]+ cycles' "$log" | tail -1 | grep -oE '[0-9]+')
            printf '\033[32mPASS\033[0m  %-22s %8s cycles\n' "$name" "${cycles:-?}"
            pass=$((pass + 1))
            continue
        fi
        got=$(grep -oE 'result [-0-9]+ /= expected' "$log" | grep -oE '[-0-9]+' | head -1)
        if [ -n "$got" ] && [ "$expected" = "$PASS_CODE" ]; then
            reason="$(explain "$src" "$got") (log: $log)"
        else
            reason="$(grep -m1 -E 'FAILED|failure|error|no halt' "$log" | sed 's/^.*(assertion [a-z]*): //') (log: $log)"
        fi
    fi
    printf '\033[31mFAIL\033[0m  %-22s %s\n' "$name" "$reason"
    fail=$((fail + 1)); failed+=("$name")
    [ "$KEEP_GOING" = 1 ] || break
done

echo "-----"
echo "sw tests: passed $pass, failed $fail${failed[*]:+ (${failed[*]})}"
[ "$fail" -eq 0 ] && [ "$pass" -gt 0 ]
