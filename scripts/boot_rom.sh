#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d sw/boot ] || { echo "run from the repository root"; exit 1; }
RAM_WORDS="${RAM_WORDS:-8192}"
ROM_WORDS="${ROM_WORDS:-256}"
PKG=rtl/soc/boot_rom_pkg.vhd
OUT=build/boot_rom
OUT="$OUT" RAM_WORDS="$RAM_WORDS" ROM_WORDS="$ROM_WORDS" CFLAGS="" scripts/boot.sh
if [ "${1:-}" = "--check" ]; then
    python3 tools/rom_pkg.py "$OUT/boot.hex" "$OUT/boot_rom_pkg.vhd" "$ROM_WORDS"
    if ! diff -q "$PKG" "$OUT/boot_rom_pkg.vhd" >/dev/null 2>&1; then
        echo "FAIL $PKG is out of date: run scripts/boot_rom.sh and commit it"
        diff "$PKG" "$OUT/boot_rom_pkg.vhd" | head -20 || true
        exit 1
    fi
    echo "OK $PKG matches sw/boot (RAM_WORDS=$RAM_WORDS)"
else
    python3 tools/rom_pkg.py "$OUT/boot.hex" "$PKG" "$ROM_WORDS"
fi