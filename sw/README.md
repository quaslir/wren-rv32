# sw/ — software for wren-rv32

Everything that runs on the CPU: the boot ROM, example programs, and the test programs that the
testbenches in `tb/cpu/` run. All scripts are started from the repository root.

```
sw/
├── include/             headers shared by all programs
│   ├── wren.h             memory map, peripheral registers, UART helpers
│   ├── wren_csr.h         machine CSR accessors and bit definitions
│   ├── wren_string.h      memcpy / memmove / memset / memcmp prototypes
│   ├── wren_test.h        CHECK / RUN / TEST_PASS for self-checking C tests
│   └── wren_test_asm.h    TEST_BEGIN / CHECK / TEST_END for assembly tests
├── lib/                 runtime for the test programs
│   ├── crt0.S             start-up: stack, .bss clear, main(), halt
│   ├── link.ld            unified memory from address 0, stack at the top of RAM
│   └── mem.c              freestanding mem* functions
├── boot/                UART boot loader in ROM (becomes rtl/soc/boot_rom_pkg.vhd)
├── apps/                example programs, also run in simulation
│   ├── io.c               switches -> Fibonacci on the outputs     scripts/io.sh
│   ├── uart.c             UART text output                         scripts/uart.sh
│   └── uart_echo.c        UART echo until '.'
├── tests/
│   ├── isa/             self-checking assembly tests, one instruction group each
│   ├── c/               self-checking C tests (+ ctest.c, compared with a host build)
│   ├── periph/          timer.c, irq.c: dedicated testbenches     scripts/timer.sh, irq.sh
│   └── system/          whole-SoC tests on tb_cpu_sys              scripts/sys.sh
└── fixtures/            pre-built images the testbenches load by default
    ├── main.s / main.c    Fibonacci(20) = 6765 -> main.hex (default INIT_FILE)
    ├── reset_pc.hex       tb_cpu_reset_pc
    └── rom_test.s         -> rom_test.hex, tb_cpu_rom (scripts/rom_test.sh)
```

## Running the tests

```bash
scripts/sw_tests.sh            # every test in sw/tests/isa and sw/tests/c
scripts/sw_tests.sh alu csr    # only tests whose name contains "alu" or "csr"
make sw-test T=hazards         # same through make
OPT=-O2 scripts/sw_tests.sh    # C tests at another optimisation level
```

Each test is built with `rv32i_zicsr`, checked to contain only instructions the core implements, turned
into a hex image and run on `tb_cpu_prog` (the whole CPU, 8192 words of RAM by default). Every C test
is first built and run on the host: if it does not pass there, the test is broken, not the CPU.
Build output, disassembly and logs are kept in `build/sw_tests/`.

## Test protocol

A test ends by writing its result to `a0` and entering a `beq x0, x0, .` loop; `tb_cpu_prog` reports the
last register write before the loop and compares it with `EXPECTED`.

| Result in `a0`    | Meaning |
|-------------------|---------|
| `0x600D` (24589)  | all checks passed |
| other (assembly)  | number of the failing `CHECK` |
| other (C)         | source line of the failing `CHECK` |

### Writing an assembly test

```asm
#include "wren_test_asm.h"

    TEST_BEGIN               /* _start, stack pointer, gp = 0 */
    li    a1, 2
    add   a2, a1, a1
    CHECK 1, a2, 4           /* check 1: a2 must be 4 */
    TEST_END                 /* pass / fail exits */
```

`t6` and `gp` belong to the macros. Use C comments (`/* */`), not `#`, because the file goes through the C
preprocessor. Put helper functions after `TEST_END` in `.text` and data in `.data`.

### Writing a C test

```c
#include "wren_test.h"

static int test_add(void)
{
    int32_t a = 2;
    OPAQUE(a);               /* keep the compiler from folding the check */
    CHECK_EQ(a + a, 4);
    return 0;
}

int main(void)
{
    RUN(test_add);
    TEST_PASS();
}
```

Markers in a comment change how a test is run:

- `wren-test: no-host` — the test cannot run on the host (inline CSR instructions, MMIO).
- `wren-test: expect=host` — compare with the value a host build returns instead of `0x600D`.
- `wren-test: expect=<n>` — compare with a fixed value.

## Tests

| Test | What it covers |
|------|----------------|
| `isa/alu_reg.S`    | R-type ALU: overflow, signed/unsigned compare, shift amount from `rs2[4:0]`, `x0` |
| `isa/alu_imm.S`    | I-type ALU: 12-bit sign extension, `sltiu` with `-1`, shifts by immediate |
| `isa/upper.S`      | `lui`, `auipc`, constants built from `lui` + negative `addi` |
| `isa/branch.S`     | all six branches taken / not taken, edges, loops, branch shadow |
| `isa/jump.S`       | `jal`/`jalr` links, offsets, bit 0 cleared, `rd == rs1`, nested calls, > 4 KiB jumps |
| `isa/load_store.S` | sign/zero extension of every lane, byte-lane stores, negative offsets |
| `isa/hazards.S`    | forwarding, newest-writer priority, load-use, load -> store/branch/`jalr` |
| `isa/csr.S`        | Zicsr instructions, WARL bits, read-only `csrrs x0`, CSR forwarding |
| `isa/sort.S`       | bubble sort in assembly, result is an ordered permutation |
| `c/arith.c`        | libgcc multiply/divide, C remainder rules, 64-bit arithmetic |
| `c/memory.c`       | struct layout, endianness, `.data`/`.bss`/`.rodata`, `mem*`, pointers |
| `c/sort.c`         | quicksort, insertion sort and heapsort agree |
| `c/checksum.c`     | CRC-32 (bitwise + table), CRC-16, Adler-32, FNV-1a check values |
| `c/recursion.c`    | recursion, Ackermann, stack arguments, function pointers, varargs, struct return |
| `c/strings.c`      | string functions, integer <-> text, `switch` without jump tables |
| `c/bitops.c`       | popcount, clz/ctz, bit reverse, rotates, sign extension, bit-fields |
| `c/matrix.c`       | matrix identities: transpose, trace, associativity |
| `c/csr.c`          | `wren_csr.h` accessors from C |
| `c/ctest.c`        | mixed workload, result compared with a host build |
