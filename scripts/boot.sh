#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d sw/boot ] || { echo "run from the repository root"; exit 1; }
OUT="${OUT:-build/boot}"
ROM_WORDS="${ROM_WORDS:-256}"
RAM_WORDS="${RAM_WORDS:-1024}"
CFLAGS="${CFLAGS:-}"
CROSS="${CROSS:-}"
if [ -z "$CROSS" ]; then
    for p in riscv64-elf- riscv64-unknown-elf- riscv32-unknown-elf- riscv32-elf-; do
        if command -v "${p}gcc" >/dev/null 2>&1; then CROSS="$p"; break; fi
    done
fi
[ -n "$CROSS" ] || { echo "no RISC-V cross compiler found (set CROSS=prefix-)"; exit 1; }
ARCH=(-march=rv32i -mabi=ilp32)
EXTRA=()
if "${CROSS}gcc" -fno-optimize-crc -x c -c /dev/null -o /dev/null 2>/dev/null; then
    EXTRA+=(-fno-optimize-crc)
fi
ROM_BYTES=$((ROM_WORDS * 4))
RAM_BYTES=$((RAM_WORDS * 4))
mkdir -p "$OUT"
"${CROSS}gcc" "${ARCH[@]}" "${EXTRA[@]}" -Os -ffreestanding -fno-builtin -fno-delete-null-pointer-checks \
    -fno-tree-loop-distribute-patterns -Wall -Wextra -nostdlib -nostartfiles \
    -DRAM_BYTES="${RAM_BYTES}u" -DBOOT_STACK_TOP="$RAM_BYTES" $CFLAGS -Isw/include \
    -Wl,--defsym=ROM_BYTES="$ROM_BYTES" -T sw/boot/rom.ld \
    sw/boot/start.S sw/boot/boot.c -lgcc -o "$OUT/boot.elf"
"${CROSS}objdump" -d "$OUT/boot.elf" > "$OUT/boot.dis"
"${CROSS}objcopy" -O binary "$OUT/boot.elf" "$OUT/boot.bin"
truncate -s %4 "$OUT/boot.bin"
od -An -v -tx4 -w4 "$OUT/boot.bin" | tr -d ' ' > "$OUT/boot.hex"
SIZE=$(stat -c %s "$OUT/boot.bin")
echo "boot ROM: $SIZE of $ROM_BYTES bytes, RAM $RAM_BYTES bytes (stack top), image max $((RAM_BYTES - 512)) bytes -> $OUT/boot.hex"
[ "$SIZE" -le "$ROM_BYTES" ] || { echo "boot image does not fit into ROM_WORDS=$ROM_WORDS"; exit 1; }