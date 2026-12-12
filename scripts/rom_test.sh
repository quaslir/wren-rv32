#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
W=build/rom_test
rm -rf "$W" && mkdir -p "$W"
python3 tools/rom_pkg.py sw/fixtures/rom_test.hex "$W/boot_rom_pkg.vhd" 256 > /dev/null
ghdl -i --std=08 --workdir="$W" $(ls rtl/*/*.vhd | grep -v '/boot_rom_pkg\.vhd$') "$W/boot_rom_pkg.vhd" tb/cpu/tb_cpu_rom.vhd
ghdl -m --std=08 --workdir="$W" tb_cpu_rom > "$W/make.log" 2>&1 || { cat "$W/make.log"; exit 1; }
nice -n 19 ghdl -r --std=08 --workdir="$W" tb_cpu_rom --ieee-asserts=disable-at-0 --assert-level=error --stop-time=10ms
