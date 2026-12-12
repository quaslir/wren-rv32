#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d tb ] || { echo "run from the repository root"; exit 1; }
DIV="${DIV:-8}"
CFLAGS="-DUART_SET_DIV=$DIV" TB=tb_cpu_uart TB_GENERICS="-gDIV=$DIV" EXPECTED=0 \
    MEM_WORDS="${MEM_WORDS:-1024}" scripts/ctest.sh "${1:-sw/apps/uart.c}"