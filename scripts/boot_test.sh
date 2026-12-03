#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d tb ] || { echo "run from the repository root"; exit 1; }
DIV="${DIV:-32}"
MEM_WORDS="${MEM_WORDS:-1024}"
ROM_WORDS="${ROM_WORDS:-256}"
MODES="${MODES:-0 1 2}"
OUT=build/boot_sim CFLAGS="-DUART_SET_DIV=$DIV -DBOOT_TIMEOUT=5000" RAM_WORDS="$MEM_WORDS" ROM_WORDS="$ROM_WORDS" scripts/boot.sh
CFLAGS="-DUART_SET_DIV=$DIV" NO_SIM=1 EXPECTED=0 MEM_WORDS="$MEM_WORDS" OUT=build/boot_img scripts/ctest.sh sw/uart.c > build/boot_sim/img.log 2>&1 \
    || { cat build/boot_sim/img.log; exit 1; }
W=build/boot_sim/ghdl
rm -rf "$W" && mkdir -p "$W"
ghdl -i --std=08 --workdir="$W" rtl/*/*.vhd tb/cpu/tb_cpu_boot.vhd
ghdl -m --std=08 --workdir="$W" tb_cpu_boot > "$W/make.log" 2>&1 || { cat "$W/make.log"; exit 1; }
rc=0
for m in $MODES; do
    if ghdl -r --std=08 --workdir="$W" tb_cpu_boot -gBOOT=build/boot_sim/boot.hex -gMODE="$m" -gDIV="$DIV" -gMEM_DEPTH="$MEM_WORDS" \
        -gROM_DEPTH="$ROM_WORDS" --assert-level=error --ieee-asserts=disable-at-0 > "$W/mode$m.log" 2>&1; then
        grep "errors: none" "$W/mode$m.log"
    else
        echo "FAIL MODE=$m (log: $W/mode$m.log)"; grep -m3 -E "error|received" "$W/mode$m.log" || true
        rc=1
    fi
done
exit $rc