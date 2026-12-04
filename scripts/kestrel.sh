#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d tb ] || { echo "run from the repository root"; exit 1; }

KESTREL_DIR="${KESTREL_DIR:-../Kestrel-RTOS}"
EXAMPLE="${EXAMPLE:-wren_tasks}"
DIV="${DIV:-8}"
TICK_HZ="${TICK_HZ:-20000}"
RAM_WORDS="${RAM_WORDS:-8192}"
OUT="build/kestrel"
KBUILD="$OUT/cmake"
TB_GENERICS="${TB_GENERICS:-}"

[ -f "$KESTREL_DIR/cmake/riscv32-wren.cmake" ] || {
    echo "Kestrel with the rv32 port not found in $KESTREL_DIR (set KESTREL_DIR)"
    exit 1
}

mkdir -p "$OUT"
cmake -S "$KESTREL_DIR" -B "$KBUILD" \
    -DCMAKE_TOOLCHAIN_FILE="$(cd "$KESTREL_DIR" && pwd)/cmake/riscv32-wren.cmake" \
    -DCMAKE_BUILD_TYPE=MinSizeRel \
    -DKESTREL_WREN_DIR="$(pwd)" \
    -DKESTREL_WREN_RAM_WORDS="$RAM_WORDS" \
    -DKESTREL_WREN_TICK_HZ="$TICK_HZ" \
    -DKESTREL_WREN_UART_DIV="$DIV" > "$OUT/cmake.log"
if ! cmake --build "$KBUILD" --target "$EXAMPLE" > "$OUT/build.log" 2>&1; then
    grep -vE "^\[|Building|Linking|Built target|^gmake|^make" "$OUT/build.log" | head -40
    echo "build failed, full log: $OUT/build.log"
    exit 1
fi
grep -E "warning|RAM:" "$OUT/build.log" || true
HEX="$KBUILD/examples/wren/$EXAMPLE.hex"
cp "$HEX" "$OUT/$EXAMPLE.hex"

TICK=$((40000000 / TICK_HZ))
WORK="$OUT/ghdl"
mkdir -p "$WORK"
ghdl -i --std=08 --workdir="$WORK" rtl/*/*.vhd tb/*/*.vhd
ghdl -m --std=08 --workdir="$WORK" tb_cpu_kestrel > /dev/null
ghdl -r --std=08 --workdir="$WORK" tb_cpu_kestrel \
    -gPROG="$OUT/$EXAMPLE.hex" -gMEM_DEPTH="$RAM_WORDS" -gDIV="$DIV" -gTICK="$TICK" $TB_GENERICS \
    --ieee-asserts=disable 2>&1 | tee "$OUT/sim.log" | grep -E "tb_cpu_kestrel|error" | head -20
grep -q "tb_cpu_kestrel PASSED" "$OUT/sim.log"