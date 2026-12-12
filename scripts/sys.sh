#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

N_RUNS=${N_RUNS:-2}
MEM_WORDS=8192
OUT=build/sys
WORK=$OUT/ghdl
mkdir -p "$OUT" "$WORK"

if command -v riscv64-elf-gcc >/dev/null; then
    CROSS=riscv64-elf
else
    CROSS=riscv64-unknown-elf
fi
CFLAGS="-march=rv32i_zicsr -mabi=ilp32 -O1 -fno-jump-tables -fno-tree-loop-distribute-patterns -ffreestanding -nostdlib -nostartfiles"

cat > "$OUT/start.s" <<EOF
    .section .text.start
    .globl _start
_start:
    li sp, $((MEM_WORDS * 4 - 16))
    call main
    add a0, a0, x0
halt:
    beq x0, x0, halt
EOF

cat > "$OUT/link.ld" <<EOF
ENTRY(_start)
SECTIONS
{
    . = 0;
    .text : { *(.text.start) *(.text*) }
    .rodata : { *(.rodata*) *(.srodata*) }
    .data : { *(.data*) *(.sdata*) }
    .bss : { *(.bss*) *(.sbss*) *(COMMON) }
    _end = .;
}
EOF

to_hex() {
    $CROSS-objcopy -O binary -j .text -j .rodata -j .data "$1.elf" "$1.bin"
    python3 - "$1.bin" "$1.hex" <<'EOF'
import sys
data = open(sys.argv[1], 'rb').read()
data += b'\0' * (-len(data) % 4)
with open(sys.argv[2], 'w') as f:
    for i in range(0, len(data), 4):
        f.write('%08x\n' % int.from_bytes(data[i:i + 4], 'little'))
EOF
    $CROSS-objdump -d "$1.elf" > "$1.dis"
}

build_c() {
    local name=$1
    $CROSS-gcc $CFLAGS -Isw/include -T "$OUT/link.ld" -o "$OUT/$name.elf" "$OUT/start.s" "sw/tests/system/$name.c" -lgcc
    to_hex "$OUT/$name"
    gcc -DHOST -O1 -I"$PWD/sw/include" -o "$OUT/${name}_host" -x c - <<EOF
#include <stdio.h>
#define main wren_main
#include "$PWD/sw/tests/system/$name.c"
#undef main
int main(void) { printf("%d\n", wren_main()); return 0; }
EOF
    "$OUT/${name}_host"
}

build_s() {
    local name=$1
    $CROSS-gcc $CFLAGS -T "$OUT/link.ld" -o "$OUT/$name.elf" "sw/tests/system/$name.S"
    to_hex "$OUT/$name"
}

$CROSS-gcc -march=rv32i -mabi=ilp32 -c -o "$OUT/rom_exec.o" sw/tests/system/rom_exec.S
$CROSS-objcopy -O binary -j .text "$OUT/rom_exec.o" "$OUT/rom_exec.bin"
python3 - "$OUT/rom_pattern.hex" "$OUT/rom_exec.bin" <<'EOF'
import sys
code = open(sys.argv[2], 'rb').read()
code += b'\0' * (-len(code) % 4)
with open(sys.argv[1], 'w') as f:
    for i in range(248):
        f.write('%08x\n' % (0x80000000 | (i << 16) | (i ^ 0x5A)))
    for i in range(0, len(code), 4):
        f.write('%08x\n' % int.from_bytes(code[i:i + 4], 'little'))
EOF

echo "== build"
build_s memmap
build_s rx_victim
EXP_PRIO=$(build_c irq_prio)
EXP_ECHO=$(build_c rx_echo)
echo "irq_prio expected $EXP_PRIO, rx_echo expected $EXP_ECHO"

python3 tools/rom_pkg.py "$OUT/rom_pattern.hex" "$OUT/boot_rom_pkg.vhd" 256 > /dev/null

echo "== analyze"
rm -rf "$WORK" && mkdir -p "$WORK"
ghdl -i --std=08 --workdir="$WORK" $(ls rtl/*/*.vhd | grep -v '/boot_rom_pkg\.vhd$') "$OUT/boot_rom_pkg.vhd" tb/cpu/tb_cpu_sys.vhd
ghdl -m --std=08 --workdir="$WORK" tb_cpu_sys > /dev/null

ECHO_TEXT='Hello, wren-rv32! RX irq echo 0123456789 ~{|}'
fails=0
run() {
    local tag=$1; shift
    if [ -n "${ONLY:-}" ] && [[ "$tag" != ${ONLY}* ]]; then
        return
    fi
    if nice -n 19 ghdl -r --std=08 --workdir="$WORK" tb_cpu_sys -gMEM_DEPTH=$MEM_WORDS "$@" \
        --ieee-asserts=disable-at-0 --assert-level=error > "$OUT/$tag.log" 2>&1; then
        grep -E "seed .*cycles" "$OUT/$tag.log" | sed 's/.*(report note): //'
        echo "PASS  $tag"
    else
        grep -E "ERROR|FAILED|error" "$OUT/$tag.log" | head -10
        echo "FAIL  $tag (log: $OUT/$tag.log)"
        fails=$((fails + 1))
    fi
}

for seed in $(seq 1 "$N_RUNS"); do
    run memmap_$seed -gPROG="$OUT/memmap.hex" -gEXPECTED=0 \
        -gRX_TEXT=Z -gWAIT_LED3=true -gSEED=$seed \
        -gMIN_ROM_ST=5 -gMIN_ROM_LD=248 -gMIN_ROM_FETCH=3 -gMIN_IO_ST_OOW=4 -gMIN_RAM_ST_IO_ALIAS=8
    run irq_prio_$seed -gPROG="$OUT/irq_prio.hex" -gEXPECTED="$EXP_PRIO" -gWAIT_LED3=true -gRAND_PRESS=true -gSEED=$seed \
        -gMIN_BOTH=8 -gMIN_MTI=20 -gMIN_PRESS=20
    run rx_echo_$seed -gPROG="$OUT/rx_echo.hex" -gEXPECTED="$EXP_ECHO" -gRX_TEXT="$ECHO_TEXT" -gEXPECT_TX="$ECHO_TEXT" \
        -gWAIT_LED3=false -gSEED=$seed -gMIN_RX_ISR=${#ECHO_TEXT}
    run rx_victim_$seed -gPROG="$OUT/rx_victim.hex" -gRESULT_ISR_RX=true -gN_RX=300 -gRX_GAP_MAX=40 -gWAIT_LED3=false \
        -gSEED=$seed -gMIN_RX_VICTIM=5 -gMIN_RX_MAIN=5 -gMIN_RX_ISR=5
done
[ "$fails" -eq 0 ] && echo "PASS: sys" || { echo "FAIL: sys ($fails)"; exit 1; }
