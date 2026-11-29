
#!/usr/bin/env bash
set -euo pipefail
[ -d rtl ] && [ -d tb ] || { echo "run from the repository root"; exit 1; }
EXPECTED=0 MEM_WORDS="${MEM_WORDS:-1024}" ./ctest.sh sw/timer.c