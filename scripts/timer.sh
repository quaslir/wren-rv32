#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d tb ] || { echo "run from the repository root"; exit 1; }
MARCH=rv32i_zicsr TB=tb_cpu_timer EXPECTED=0 MEM_WORDS="${MEM_WORDS:-1024}" scripts/ctest.sh sw/tests/periph/timer.c