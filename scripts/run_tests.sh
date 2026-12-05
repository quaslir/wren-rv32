#!/usr/bin/env bash
# Runs every testbench in tb/*/ with GHDL (VHDL-2008).
# Exit code is non-zero if analysis fails or any testbench fails.
# Logs: $LOG_DIR/<name>.log (default /tmp).
# Program testbenches (tb_cpu_io, tb_cpu_irq, tb_cpu_timer) need a compiled hex and EXPECTED:
# they run through scripts/io.sh, irq.sh, timer.sh and ctest.sh at the end, if a RISC-V gcc is installed.
# NO_PROGRAMS=1 skips that part.
set -uo pipefail   # no -e: failures are counted, not fatal
cd "$(dirname "$0")/.."

LOG_DIR="${LOG_DIR:-/tmp}"
mkdir -p "$LOG_DIR"

SKIP=(tb_cpu_prog tb_cpu_io tb_cpu_irq tb_cpu_timer tb_cpu_uart tb_cpu_boot tb_cpu_kestrel)

rm -f work-obj08.cf
if ! ghdl -i --std=08 rtl/*/*.vhd tb/*/*.vhd; then
    echo "FAIL  ghdl -i (import/analysis)"
    exit 1
fi

pass=0; fail=0; failed=()

run() {
    local name="$1" logname="$2"; shift 2
    local log="$LOG_DIR/$logname.log"
    local rc reason=""
    if ! ghdl -m --std=08 "$name" > "$log" 2>&1; then
        reason="elaboration"
    else
        timeout 60 ghdl -r --std=08 "$name" --ieee-asserts=disable-at-0 --assert-level=error --stop-time=10ms "$@" >> "$log" 2>&1
        rc=$?
        if [ "$rc" -eq 124 ]; then
            reason="timeout"
        elif [ "$rc" -ne 0 ]; then
            reason="exit $rc"
        elif grep -q 'simulation stopped by --stop-time' "$log"; then
            reason="stop-time"
        fi
    fi
    if [ -z "$reason" ]; then
        echo "PASS  $name $*"; pass=$((pass + 1))
    else
        echo "FAIL ($reason)  $name $*  (log: $log)"; fail=$((fail + 1)); failed+=("$logname")
    fi
}

program() {
    local name="$1"; shift
    local log="$LOG_DIR/prog_$name.log"
    if "$@" > "$log" 2>&1; then
        echo "PASS  $name"; pass=$((pass + 1))
    else
        echo "FAIL  $name  (log: $log)"; fail=$((fail + 1)); failed+=("prog_$name")
    fi
}

skipped() {
    local x
    for x in "${SKIP[@]}"; do
        [ "$x" = "$1" ] && return 0
    done
    return 1
}

for tb in $(grep -hoP '^entity\s+\K\w+' tb/*/*.vhd); do
    if skipped "$tb"; then
        continue
    fi
    run "$tb" "$tb"
done

if grep -qP '^entity\s+tb_cpu_prog\b' tb/*/*.vhd; then
    run tb_cpu_prog tb_cpu_prog_main -gPROG=sw/main.hex -gEXPECTED=6765
fi

if [ "${NO_PROGRAMS:-0}" = "1" ]; then
    echo "SKIP  C programs (NO_PROGRAMS=1)"
elif command -v riscv64-elf-gcc > /dev/null || command -v riscv64-unknown-elf-gcc > /dev/null; then
    [ -x scripts/ctest.sh ] && program ctest scripts/ctest.sh
    [ -x scripts/io.sh ]    && program io    scripts/io.sh
    [ -x scripts/irq.sh ]   && program irq   scripts/irq.sh
    [ -x scripts/timer.sh ] && program timer scripts/timer.sh
    [ -x scripts/uart.sh ]  && program uart  scripts/uart.sh
    [ -x scripts/uart_echo.sh ] && program uart_echo scripts/uart_echo.sh
    [ -x scripts/boot_test.sh ] && program boot scripts/boot_test.sh
else
    echo "SKIP  C programs (no riscv64-elf-gcc / riscv64-unknown-elf-gcc)"
fi

echo "-----"
echo "passed: $pass, failed: $fail"
[ "$fail" -gt 0 ] && echo "failed: ${failed[*]}"
[ "$fail" -eq 0 ]