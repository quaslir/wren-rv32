#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/.."

RT_COMMIT=${RT_COMMIT:-77a23fc344f6c89305c95d58aa4cf959f7d014b0}
RT=${RISCV_TESTS_DIR:-build/riscv-tests}
OUT=build/rv32ui
WORK=$OUT/ghdl
SKIP=${RT_SKIP:-" fence_i ma_data fence "}
mkdir -p "$OUT/env" "$WORK"

if command -v riscv64-elf-gcc >/dev/null; then
    CROSS=riscv64-elf
else
    CROSS=riscv64-unknown-elf
fi

if [ ! -d "$RT/isa/rv32ui" ]; then
    rm -rf "$RT"
    git init -q "$RT"
    git -C "$RT" fetch -q --depth 1 https://github.com/riscv-software-src/riscv-tests.git "$RT_COMMIT"
    git -C "$RT" checkout -q FETCH_HEAD
fi

cat > "$OUT/env/riscv_test.h" <<'H'
#ifndef WREN_RISCV_TEST_H
#define WREN_RISCV_TEST_H
#define RVTEST_RV32U .macro init; .endm
#define RVTEST_RV64U RVTEST_RV32U
#define TESTNUM gp
#define RVTEST_CODE_BEGIN .section .text.start; .globl _start; _start: li TESTNUM, 0;
#define RVTEST_CODE_END
#define RVTEST_PASS li a0, 0x600D; add a0, a0, x0; 1: beq x0, x0, 1b;
#define RVTEST_FAIL addi a0, TESTNUM, 0; add a0, a0, x0; 1: beq x0, x0, 1b;
#define RVTEST_DATA_BEGIN .data; .balign 16;
#define RVTEST_DATA_END
#endif
H

cat > "$OUT/link.ld" <<'L'
ENTRY(_start)
SECTIONS
{
    . = 0;
    .text : { *(.text.start) *(.text*) }
    . = ALIGN(16);
    .data : { *(.data*) *(.sdata*) *(.rodata*) }
    .bss : { *(.bss*) *(.sbss*) }
}
L

ghdl -i --std=08 --workdir="$WORK" rtl/*/*.vhd tb/cpu/tb_cpu.vhd
ghdl -m --std=08 --workdir="$WORK" tb_cpu_prog > /dev/null

pass=0; fail=0; failed=()
for src in "$RT"/isa/rv32ui/*.S; do
    t=$(basename "$src" .S)
    case "$SKIP" in *" $t "*) echo "SKIP  $t"; continue ;; esac
    if ! $CROSS-gcc -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -I"$OUT/env" -I"$RT/isa/macros/scalar" \
        -T "$OUT/link.ld" -o "$OUT/$t.elf" "$src" > "$OUT/$t.build.log" 2>&1; then
        echo "FAIL  $t (build, $OUT/$t.build.log)"; fail=$((fail + 1)); failed+=("$t"); continue
    fi
    $CROSS-objcopy -O binary "$OUT/$t.elf" "$OUT/$t.bin"
    python3 - "$OUT/$t.bin" "$OUT/$t.hex" <<'P'
import sys
d = open(sys.argv[1], 'rb').read()
d += b'\0' * (-len(d) % 4)
open(sys.argv[2], 'w').write(''.join('%08x\n' % int.from_bytes(d[i:i + 4], 'little') for i in range(0, len(d), 4)))
P
    if ghdl -r --std=08 --workdir="$WORK" tb_cpu_prog -gPROG="$OUT/$t.hex" -gEXPECTED=24589 -gMEM_DEPTH=8192 \
        -gMAX_CYCLES=200000 --ieee-asserts=disable-at-0 --assert-level=error > "$OUT/$t.log" 2>&1; then
        echo "PASS  $t"; pass=$((pass + 1))
    else
        echo "FAIL  $t: $(grep -m1 -E 'FAILED|failure|error' "$OUT/$t.log")"; fail=$((fail + 1)); failed+=("$t")
    fi
done
echo "rv32ui: passed $pass, failed $fail ${failed[*]:-}"
[ "$fail" -eq 0 ]
