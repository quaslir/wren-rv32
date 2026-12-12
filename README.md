# wren-rv32

[![CI](https://github.com/quaslir/wren-rv32/actions/workflows/ci.yml/badge.svg)](https://github.com/quaslir/wren-rv32/actions/workflows/ci.yml)

A RISC-V (RV32I + Zicsr) processor written from scratch in VHDL-2008: a **5-stage pipeline** with full forwarding, load-use stalls, branch flushing and **precise machine-mode interrupts**, running GCC-compiled C programs. Target board: Intel/Terasic **DE10-Lite** (MAX 10 `10M50DAF484C7G`).

Built for the *Computer Architecture & Synthesis* course at Saxion University of Applied Sciences, and grown beyond it.

![wren-rv32 pipeline](docs/rtl.svg)

*The pipeline: five stages separated by pipeline registers. The controller (dashed, top) carries control signals alongside the data; the hazard unit (bottom) drives forwarding, stalls and flushes. Red dashed lines are forwarding paths, blue lines belong to the CSR / interrupt logic.*

## Highlights

- **5-stage pipeline** (IF, ID, EX, MEM, WB), structured after Harris & Harris, *Digital Design and Computer Architecture: RISC-V Edition*, §7.5.
- **Hazard handling**: forwarding from MEM and WB into EX, a one-cycle stall for load-use, a two-cycle flush on any redirect (taken branch, `jal`, `jalr`, `mret`, interrupt).
- **Precise interrupts**: one external interrupt source with `mstatus`, `mie`, `mip`, `mtvec`, `mepc`, `mcause` and `mret`. Older instructions complete; the instruction in EX and everything younger leave no trace.
- **Memory-mapped I/O**: LEDs, switches, 7-segment display and a button interrupt.
- **Runs C**: `riscv64-elf-gcc -march=rv32i_zicsr`, including an interrupt handler written with `__attribute__((interrupt("machine")))`.
- **Verification**: reference models, exhaustive and constrained-random testbenches, an instruction-set simulator that checks the pipeline instruction by instruction, and mutation testing. Every testbench runs in CI.

## Pipeline

| Stage | What happens |
|---|---|
| **IF** | `PC` selects the next address: `pc+4`, branch/jump target, `mtvec` (interrupt) or `mepc` (`mret`). Instruction fetch from RAM port A. |
| **ID** | Decode (`control_unit`), register file read, immediate generation. The register file writes on the **falling** clock edge, so a value written in WB is readable in ID in the same cycle. |
| **EX** | Forwarding muxes, ALU, branch decision, branch/jump target (`jalr` clears bit 0), misaligned-access detection, CSR read/modify/write. |
| **MEM** | RAM port B and MMIO, `store_align` (byte lanes + `be`), `load_ext` (sign/zero extension). |
| **WB** | Result is written to the register file. |

Each pipeline register is a generic `pipe_reg` (`clk, rst, en, clr, d → q`, priority `rst > clr > en`), one instance per signal. Control signals and a `valid` bit are cleared on a flush; data registers are not.

### Hazards

| Hazard | Detected when | Action | Cost |
|---|---|---|---|
| Data (ALU result) | `rs1_e`/`rs2_e` equals `rd_m` or `rd_w` of an instruction that writes a register, register is not `x0` | forward `ex_result_m` (`10`) or `result_w` (`01`); MEM has priority because it is newer | 0 cycles |
| Load-use | load in EX and its `rd` is `rs1_d` or `rs2_d` of the instruction in ID | stall IF and ID, insert a bubble in EX | 1 cycle |
| Control | `pc_src ≠ 00` in EX (taken branch, jump, `mret`, interrupt) | flush ID and EX | 2 cycles |

A redirect takes priority over a load-use stall: if an interrupt is taken on a load, the load is cancelled anyway, and holding the PC would stop it from loading `mtvec`.

Forwarded operands are used everywhere in EX: ALU inputs, store data, the `jalr` base and the CSR source operand.

## Interrupts

The interrupt is taken on the instruction in **EX** and only if that slot holds a real instruction (`valid_e = 1`, not a bubble):

```
take_irq = irq and valid_e and mie.MEIE and mstatus.MIE
```

On `take_irq`:

- instructions in MEM and WB (older) complete;
- the instruction in EX is cancelled: its register write and memory write are masked on the way into EX/MEM, its CSR write and `mret` are masked in EX;
- ID and IF are flushed;
- `mepc ← pc_e`, `mcause ← 0x8000_000B`, `MPIE ← MIE`, `MIE ← 0`, `pc ← mtvec`.

`mret` executes in EX: `MIE ← MPIE`, `MPIE ← 1`, `pc ← mepc`, so the cancelled instruction runs again. General-purpose registers are saved by the handler (the compiler does this for `interrupt("machine")` functions), as on most RISC-V cores.

| CSR | Address | Implemented bits |
|---|---|---|
| `mstatus` | `0x300` | MIE (3), MPIE (7) |
| `mie` | `0x304` | MEIE (11) |
| `mtvec` | `0x305` | direct mode, bits 1:0 read as 0 |
| `mepc` | `0x341` | bits 1:0 read as 0 |
| `mcause` | `0x342` | 32 bits, `0x8000_000B` on an external interrupt |
| `mip` | `0x344` | MEIP (11), read-only, reflects the interrupt line |

Other CSR addresses read as 0 and ignore writes. `csrrs`/`csrrc` with `rs1 = x0` (or `uimm = 0`) do not write, as the specification requires.

The interrupt latency is longer than on a single-cycle core: a store that raises the interrupt flag reaches MEM before the flag is set, so the interrupt is taken one or two instructions later. The RISC-V specification does not guarantee when an asynchronous interrupt is taken, so software has to wait for the handler instead of checking for its effect right after the store.

## Instruction set

- **RV32I**: 37 of 40 instructions: all arithmetic, logic, shifts, compares, `lui`, `auipc`, branches, `jal`, `jalr`, and all byte/half/word loads and stores.
- **Zicsr**: `csrrw`, `csrrs`, `csrrc`, `csrrwi`, `csrrsi`, `csrrci`.
- **Privileged**: `mret`.
- Not implemented yet: `fence`, `ecall`, `ebreak`, `wfi`. They are decoded as illegal instructions. The `illegal` and `misaligned` outputs flag the event, but there are no traps for synchronous exceptions yet.

## Memory map

One unified (von Neumann) memory: code and data start at address 0, the stack grows down from the top. Bit 31 of the address selects MMIO.

| Address | Register | Write | Read |
|---|---|---|---|
| `0x0000_0000` … | RAM | `be` byte enables | — |
| `0x8000_0000` | LED (10 bits) | per byte | current value |
| `0x8000_0004` | SW (10 bits) | ignored | switch state |
| `0x8000_0008` | HEX (24 bits, 6 digits) | per byte | current value |
| `0x8000_000C` | IRQ | bit 0 = 1 clears the flag, bit 1 = 1 sets it (software interrupt) | bit 0 = flag |
| other | — | ignored | 0 |

The interrupt flag is set on a rising edge of the button and stays set until the handler clears it (level-sensitive interrupt).

## Performance

| Workload | Result |
|---|---|
| Random programs (`tb_core`), no interrupts | CPI 1.32 |
| Random programs (`tb_core`), ~1 interrupt per 50 instructions | CPI 1.38 |
| Random programs, no branches (`STAGE=3`) | CPI 1.05 (load-use only) |
| `sw/tests/c/ctest.c` (sorting, division, recursion, byte/half accesses) | 12 247 cycles, result `2111261659` |
| `sw/apps/io.c` | switches → Fibonacci on HEX, worst response 358 cycles |
| `sw/tests/periph/irq.c` with random button presses | 160–169 presses + 10 software interrupts, all taken |

Fmax and resource usage on the MAX 10: to be measured.

## Repository layout

```
wren-rv32/
├── rtl/          VHDL sources (core, controller, datapath, hazard_unit, csr, ram, mmio, ...)
├── tb/           testbenches, grouped like rtl/
│   ├── common/   adder, mux*
│   ├── core/     alu, control_unit, controller, core, csr, datapath, hazard_unit, ...
│   ├── soc/      gpio, hex, irqc, mmio, ram, timer, uart
│   ├── cpu/      whole-system testbenches (tb_cpu_prog, tb_cpu_io, tb_cpu_irq, tb_cpu_boot, ...)
│   └── data/     *.hex test fixtures
├── sw/           software (see sw/README.md)
│   ├── include/  wren.h, wren_csr.h, test headers
│   ├── lib/      crt0.S, link.ld, mem.c
│   ├── boot/     UART boot loader (ROM)
│   ├── apps/     io.c, uart.c, uart_echo.c
│   ├── tests/    isa/ (asm), c/, periph/, system/
│   └── fixtures/ pre-built hex images for testbenches
├── docs/         pipeline.svg
├── quartus/      Quartus project (.qpf/.qsf)
├── scripts/      build and test scripts, run from the repository root
│   ├── run_tests.sh  runs every testbench
│   ├── sw_tests.sh   self-checking asm + C tests from sw/tests/isa and sw/tests/c
│   ├── ctest.sh      compiles a C program, runs it on the CPU, compares with the host result
│   ├── io.sh         io.c + tb_cpu_io
│   ├── irq.sh        irq.c + tb_cpu_prog + tb_cpu_irq with random button presses
│   ├── timer.sh, uart.sh, uart_echo.sh
│   └── boot.sh, boot_test.sh   UART boot ROM build and test
└── .github/workflows/ci.yml
```

## Running

Requirements: GHDL ≥ 4.1 (`--std=08`), `riscv64-elf-gcc` (or `riscv64-unknown-elf-gcc`), a host `gcc` for expected results, GTKWave for waveforms, Quartus Prime Lite for synthesis.

```bash
scripts/run_tests.sh        # every testbench
scripts/sw_tests.sh         # self-checking asm + C tests (sw/tests/isa, sw/tests/c)
scripts/ctest.sh            # sw/tests/c/ctest.c on the CPU
scripts/io.sh               # memory-mapped I/O
scripts/irq.sh              # interrupts: software, then random button presses with 3 seeds

# the core against the ISS, one pipeline feature at a time
ghdl -r --std=08 tb_core -gSTAGE=1 --ieee-asserts=disable-at-0   # no hazard logic (nops in between)
ghdl -r --std=08 tb_core -gSTAGE=2 --ieee-asserts=disable-at-0   # + forwarding
ghdl -r --std=08 tb_core -gSTAGE=3 --ieee-asserts=disable-at-0   # + load-use stall
ghdl -r --std=08 tb_core -gSTAGE=4 --ieee-asserts=disable-at-0   # + branches, CSRs, interrupts
```

## Verification

| Testbench | Approach |
|---|---|
| `tb_alu`, `tb_extend`, `tb_store_align`, `tb_load_ext`, `tb_mux*`, `tb_adder`, `tb_pipe_reg`, `tb_pc_reg`, `tb_regfile`, `tb_ram`, `tb_mmio`, `tb_csr` | reference model per block, exhaustive where the input space allows, random otherwise |
| `tb_control_unit` | every opcode × funct3 × funct7 combination plus 200k random words (9.7M checks) |
| `tb_hazard_unit` | exhaustive over representative register numbers, full 5-bit fields, 300k random (5.9M checks) |
| `tb_controller` | model of the E/M/W control pipeline; every output checked in its own stage, with flushes, resets, bubbles, interrupts and `mret` |
| `tb_datapath` | the testbench drives forwarding, stalls, flushes and control at random and checks every stage against a model of the pipeline registers and CSRs |
| `tb_core` | generates a random program (branches, jumps, loads/stores of every width, misaligned accesses, CSR instructions, an interrupt handler) and runs an **instruction-set simulator in lockstep with the pipeline**: every register write in WB and every memory write is compared in program order. Interrupts are raised at random; the testbench reads where the pipeline took them, and the ISS inserts the trap at exactly that instruction, so any lost, duplicated or out-of-order effect is caught. Without interrupts the exact cycle count is checked too. |
| `tb_cpu_prog`, `tb_cpu_io`, `tb_cpu_irq` | whole system with real programs compiled by GCC |

Each testbench is checked by **mutation testing**: deliberate bugs are inserted into the RTL (wrong forwarding priority, missing stall, `mepc` from the wrong stage, a cancelled instruction still writing its register, ...) and the testbench has to fail. `tb_core` catches all 15 non-equivalent interrupt and hazard mutations tried.

## History

- `main` (tagged): single-cycle version of the same core with MMIO and interrupts, verified with the same programs.
- `pipeline`: this 5-stage version.

## Roadmap

- Synthesis report: Fmax and resources on the MAX 10.
- Block RAM (M9K) with synchronous read, aligned to the pipeline stages.
- Demo on the DE10-Lite: switches, 7-segment display, button interrupt.
- Synchronous exceptions (`ecall`, `ebreak`, illegal instruction, misaligned access), `fence` and `wfi` as no-ops: full RV32I.
- UART and a machine timer, then a small preemptive RTOS on wren.
- `riscv-tests` (rv32ui) in CI.