#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d sw/boot ] || { echo "run from the repository root"; exit 1; }
RAM_WORDS="${RAM_WORDS:-8192}"
ROM_WORDS="${ROM_WORDS:-256}"
PKG=rtl/soc/boot_rom_pkg.vhd
if [ "${1:-}" = "--check" ]; then
    exec python3 tools/rom_pkg.py --check "$PKG" "$ROM_WORDS" "$RAM_WORDS"
fi
OUT=build/boot_rom
OUT="$OUT" RAM_WORDS="$RAM_WORDS" ROM_WORDS="$ROM_WORDS" CFLAGS="" scripts/boot.sh
python3 tools/rom_pkg.py "$OUT/boot.hex" "$PKG" "$ROM_WORDS" "$RAM_WORDS"