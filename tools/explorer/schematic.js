"use strict";
/* Schematic of wren-rv32: blocks and nets with their RTL locations. Coordinates are in a 1900 × 1040 viewBox. */
const $ = s => document.querySelector(s);
const hex = (v, n = 8) => '0x' + ((v >>> 0).toString(16).padStart(n, '0'));
const esc = s => String(s).replace(/[&<>"]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));

/* ===================== BLOCKS ===================== */
// shape: rect [x,y,w,h] or poly [[x,y]...]; clk: [x,y] draws a clock wedge.
// inst: instance label or signal name searched for in `file` by the Source tab; ent: VHDL entity (or how it is built).
const BLOCKS = [
 // pipeline registers
 {id:'ifid', cls:'pipe', name:'IF/ID', inst:'if_id_instr', ent:'pipe_reg', file:'rtl/core/datapath.vhd', rect:[352,300,16,490],
  t:[[360,806,'IF/ID','middle','i']],
  desc:'Four pipe_reg instances between fetch and decode (if_id_instr, if_id_pc, if_id_pc4, if_id_valid). They hold the fetched instruction, its PC, PC+4 and a valid bit. en = not stall_d freezes them during a load-use stall. flush_d clears only instr and valid (instr becomes 0, which decodes as illegal but valid_d = 0 hides that).'},
 {id:'idex', cls:'pipe', name:'ID/EX', inst:'id_ex_rd1', ent:'pipe_reg / process', file:'rtl/core/datapath.vhd, rtl/core/controller.vhd', rect:[752,300,16,490], rect2:[752,60,16,190],
  t:[[760,806,'ID/EX','middle','i'],[760,56,'ctl','middle','i']],
  desc:'Data half (datapath): rd1, rd2, pc, pc+4, imm, rs1, rs2, rd. These always load and are never cleared. Control half (controller process): reg_write, alu_op, alu_src, alu_src_a, branch, jump, jalr, mem_write, mem_access, result_src, funct3, valid, csr_we, mret, ecall. flush_e clears only the control half, which turns the instruction into a bubble.'},
 {id:'exmem', cls:'pipe', name:'EX/MEM', inst:'ex_mem_alu', ent:'pipe_reg / process', file:'rtl/core/datapath.vhd, rtl/core/controller.vhd', rect:[1242,300,16,490], rect2:[1242,60,16,190],
  t:[[1250,806,'EX/MEM','middle','i'],[1250,56,'ctl','middle','i']],
  desc:'Holds alu_result_m (memory address), write_data_m (forwarded rs2), ex_result_m (ResultMux output) and rd_m. Control: reg_write_m, mem_write_m and mem_read_m are loaded as reg_write_e / mem_write_e / (result_src_e = 001) AND NOT mis AND NOT take_irq, which is how an interrupt or a misaligned access cancels the instruction leaving EX. Also funct3_m and result_src_m.'},
 {id:'memwb', cls:'pipe', name:'MEM/WB', inst:'io_rd_w', ent:'pipe_reg / process', file:'rtl/soc/cpu.vhd, rtl/core/datapath.vhd, rtl/core/core.vhd', rect:[1590,300,16,490], rect2:[1590,60,16,190],
  t:[[1598,806,'MEM/WB','middle','i'],[1598,56,'ctl','middle','i']],
  desc:'Spread over three files. Datapath: ex_result_w, rd_w and load_w. Core: funct3_wb and addr_lo_wb (pipe_reg instances) for load_ext. Cpu: io_rd_w (the MMIO read value), is_io_w = a[31] and is_rom_w to steer the read data. The RAM and ROM data ports have their own output register (q_b) on this same edge, which is why load data only exists in WB. Control half: reg_write_w.'},
 // IF
 {id:'pcmux', cls:'dp', st:'IF', name:'PCMux', inst:'PCMux', ent:'mux4', file:'rtl/core/datapath.vhd', poly:[[50,420],[80,435],[80,525],[50,540]],
  t:[[53,438,'11','start','p'],[53,468,'10','start','p'],[53,498,'01','start','p'],[53,528,'00','start','p'],[65,556,'PCMux','middle','i']],
  desc:'Chooses the next PC. 00 = pc_plus4 (sequential), 01 = pc_target (taken branch or jump from EX), 10 = mtvec (interrupt or ecall), 11 = mepc (mret). Select is pc_src from the controller, priority irq/ecall > mret > taken.'},
 {id:'pcreg', cls:'dp', st:'IF', name:'pc_reg', inst:'pc_reg_inst', ent:'pc_reg', file:'rtl/core/pc_reg.vhd', rect:[105,450,45,60],
  t:[[127.5,443,'pc_reg','middle','t'],[131,522,'en','start','i']],
  desc:'Program counter register (32 bits; the WIDTH generic is gone). Loads pc_next on the rising edge when en = stall_f_inv (not stall_f). On reset it loads the RESET_PC generic: 0 for a program in RAM, 0x4000_0000 on the board, which boots from the ROM. Held for one cycle during a load-use stall so the same instruction is fetched again.'},
 {id:'imux', cls:'dp', st:'IF', name:'imem_addr select', inst:'imem_addr', ent:'(concurrent)', file:'rtl/core/datapath.vhd', poly:[[175,400],[195,410],[195,460],[175,470]],
  t:[[178,416,'0','start','p'],[178,454,'1','start','p']],
  desc:'imem_addr <= RESET_PC when rst = 1, else pc_next when stall_f = 0, else pc. The memories register their read address at the rising edge, so they are given the PC the fetch will have after the edge. During a stall the PC holds and so does the read address.'},
 {id:'ramA', cls:'top', st:'IF', name:'ram (port A)', inst:'MEM', ent:'ram', file:'rtl/soc/ram.vhd', rect:[215,385,95,65], clk:[228,450],
  t:[[262,402,'ram','middle','t'],[221,422,'addr_a','start','p'],[304,422,'rd_a','end','p'],[268,436,'port A · fetch','middle','i']],
  desc:'Instruction port of the shared RAM (instance MEM in cpu.vhd, MEM_DEPTH = 8192 words on the board). Synchronous: q_a <= mem(addr_a[..:2]) at the rising edge, built from four byte lanes so Quartus infers block RAM. INIT_FILE = "" (as in fpga_top) now gives an all-zero RAM through load_init instead of failing. ok_a remembers whether the address was inside DEPTH; outside it reads 0.'},
 {id:'romA', cls:'top', st:'IF', name:'rom (port A)', inst:'BOOT_ROM', ent:'rom', file:'rtl/soc/rom.vhd, rtl/soc/boot_rom_pkg.vhd, rtl/soc/cpu.vhd', rect:[215,470,95,65], clk:[228,535],
  t:[[262,488,'boot rom','middle','t'],[221,506,'addr_a','start','p'],[304,506,'rd_a','end','p'],[268,520,'A · 0x40000000','middle','i']],
  desc:'Instance BOOT_ROM of the rom entity. Its contents are the BOOT_ROM constant in boot_rom_pkg (256 words), generated from sw/boot by scripts/boot_rom.sh and tools/rom_pkg.py together with a source hash that --check verifies. Both ports index addr(9:2) and read 0 unless addr(29:10) = 0; cpu passes "00" & addr(29:0), so 0x4000_0000 maps to word 0. The loader waits for "WREN", a length, the image and a CRC32 over the UART, copies the image to RAM at 0 and runs it.'},
 {id:'irom', cls:'top', st:'IF', name:'instr select', inst:'instr', ent:'cpu (concurrent)', file:'rtl/soc/cpu.vhd', poly:[[322,405],[340,414],[340,546],[322,555]],
  t:[[325,422,'0','start','p'],[325,506,'1','start','p']],
  desc:'instr <= rom_instr when is_rom_f = 1 else ram_instr. is_rom_f is imem_addr(30) registered on the same edge as the memories, so it always describes the word now on rd_a.'},
 {id:'add4', cls:'dp', st:'IF', name:'adder (+4)', inst:'adder_inst', ent:'adder', file:'rtl/core/datapath.vhd', poly:[[200,610],[250,635],[250,665],[200,690],[200,660],[210,650],[200,640]],
  t:[[232,654,'+','middle','t'],[186,679,'4','middle','p'],[225,705,'adder_inst','middle','i']],
  desc:'pc + 4 (constant PC_STEP). Feeds PCMux input 00 and travels down the pipeline as pc_plus4_d / pc_plus4_e for the jal/jalr link value.'},
 // ID
 {id:'cu', cls:'core', st:'ID', name:'control_unit', inst:'control_unit_inst', ent:'control_unit', file:'rtl/core/control_unit.vhd', rect:[420,70,200,170],
  t:[[520,64,'controller · control_unit','middle','t'],[426,229,'instr','start','p'],[614,94,'control_unit_inst','end','i'],[614,112,'reg_write result_src','end','i'],[614,124,'mem_write mem_access','end','i'],[614,136,'branch jump jalr','end','i'],[614,148,'alu_op alu_src alu_src_a','end','i'],[614,160,'csr_we mret ecall illegal','end','i'],[614,218,'imm_src','end','p']],
  desc:'Combinational main decoder on instr_d (instance control_unit_inst inside controller). Looks at opcode, funct3 and funct7 and produces every control signal for the instruction in ID. SYSTEM with funct3 = 000: 0x30200073 mret, 0x00000073 ecall, 0x10500073 wfi (decoded as a nop), anything else (ebreak) illegal. Defaults are all 0, so a bubble (instr = 0) only raises illegal, which valid hides. imm_src goes straight to extend; the rest is registered into the ID/EX control half.'},
 {id:'rf', cls:'dp', st:'ID', name:'regfile', inst:'regfile_inst', ent:'regfile', file:'rtl/core/regfile.vhd', rect:[440,310,160,170],
  t:[[446,334,'ra1','start','p'],[446,374,'ra2','start','p'],[446,414,'wa','start','p'],[446,454,'wd','start','p'],[594,334,'rd1','end','p'],[594,439,'rd2','end','p'],[545,400,'regfile','middle','t'],[545,413,'regfile_inst','middle','i'],[545,470,'writes on falling edge','middle','i']],
  desc:'32 × 32-bit registers, two asynchronous read ports and one write port. Writes happen on the falling clock edge when we = reg_write_w and wa ≠ 0, so an instruction in ID reads a value written by WB in the same cycle. That is why there is no third forwarding path. x0 is never written.'},
 {id:'ext', cls:'dp', st:'ID', name:'extend', inst:'extend_inst', ent:'extend', file:'rtl/core/extend.vhd', poly:[[440,672],[600,660],[600,712],[440,712]],
  t:[[520,700,'extend','middle','t']],
  desc:'Immediate generator. imm_src: 000 I-type, 001 S-type, 010 B-type, 011 J-type, 100 U-type. Sign-extends from instr[31] except U-type, which puts instr[31:12] in the top and zeros below.'},
 // EX
 {id:'fwdA', cls:'hz', st:'EX', name:'forward_a_mux', inst:'forward_a_mux', ent:'mux4', file:'rtl/core/datapath.vhd', poly:[[810,315],[840,330],[840,395],[810,410]],
  t:[[813,333,'00','start','p'],[813,353,'01','start','p'],[813,373,'10','start','p'],[813,393,'11','start','p'],[806,393,'0','end','i']],
  desc:'Operand A forwarding mux. 00 = rd1_e from the register file, 01 = result_w from WB (including load data), 10 = ex_result_m from MEM, 11 = 0 (unused). The output fwd_a_e feeds the ALU A mux, the jalr target base and the CSR source.'},
 {id:'fwdB', cls:'hz', st:'EX', name:'forward_b_mux', inst:'forward_b_mux', ent:'mux4', file:'rtl/core/datapath.vhd', poly:[[810,420],[840,435],[840,500],[810,515]],
  t:[[813,438,'00','start','p'],[813,458,'01','start','p'],[813,478,'10','start','p'],[813,498,'11','start','p'],[806,498,'0','end','i']],
  desc:'Operand B forwarding mux, same encoding as A. Its output fwd_b_e feeds the ALU B mux and is also the store data (write_data_m) carried into MEM.'},
 {id:'srcA', cls:'dp', st:'EX', name:'srca_mux', inst:'srca_mux', ent:'mux2', file:'rtl/core/datapath.vhd', poly:[[900,341],[925,354],[925,402],[900,415]],
  t:[[903,366,'0','start','p'],[903,396,'1','start','p']],
  desc:'ALU operand A: 0 = fwd_a_e (rs1), 1 = pc_e. Select alu_src_a_e is 1 only for auipc.'},
 {id:'srcB', cls:'dp', st:'EX', name:'mux2_inst', inst:'mux2_inst', ent:'mux2', file:'rtl/core/datapath.vhd', poly:[[900,451],[925,464],[925,512],[900,525]],
  t:[[903,471,'0','start','p'],[903,509,'1','start','p']],
  desc:'ALU operand B: 0 = fwd_b_e (rs2), 1 = imm_e. Select alu_src_e is 1 for I-type ALU, loads, stores, jalr and auipc.'},
 {id:'tbase', cls:'dp', st:'EX', name:'target_base_mux', inst:'target_base_mux', ent:'mux2', file:'rtl/core/datapath.vhd', poly:[[900,591],[925,603],[925,635],[900,647]],
  t:[[903,609,'0','start','p'],[903,639,'1','start','p'],[912,662,'target_base_mux','middle','i']],
  desc:'Base for the jump target: 0 = pc_e (branches, jal), 1 = fwd_a_e (jalr uses rs1). Select jalr_e.'},
 {id:'alu', cls:'dp', st:'EX', name:'alu', inst:'alu_inst', ent:'alu', file:'rtl/core/alu.vhd', poly:[[960,330],[1030,365],[1030,495],[960,530],[960,450],[972,430],[960,410]],
  t:[[1003,435,'alu','middle','t'],[1003,448,'alu_inst','middle','i']],
  desc:'32-bit ALU. alu_op: 0000 ADD, 1000 SUB, 0001 SLL, 0010 SLT, 0011 SLTU, 0100 XOR, 0101 SRL, 0110 OR, 0111 AND, 1101 SRA. zero = (result = 0) drives branch resolution: beq/bne use SUB, blt/bge use SLT, bltu/bgeu use SLTU, and taken = funct3[2] xor zero xor funct3[0].'},
 {id:'pct', cls:'dp', st:'EX', name:'PCTarget', inst:'PCTarget', ent:'adder', file:'rtl/core/datapath.vhd', poly:[[960,600],[1010,625],[1010,675],[960,700],[960,660],[970,650],[960,640]],
  t:[[992,654,'+','middle','t'],[985,716,'PCTarget','middle','i']],
  desc:'Jump and branch target adder: target_base + imm_e. Branches are resolved in EX, so a taken branch costs two flushed instructions.'},
 {id:'clr0', cls:'dp', st:'EX', name:'bit-0 clear', inst:'pc_target', ent:'(concurrent)', file:'rtl/core/datapath.vhd', rect:[1030,635,60,30],
  t:[[1060,654,'[31:1]&0','middle','p']],
  desc:'pc_target <= target_sum(31 downto 1) & \'0\'. Clearing bit 0 is required by the spec for jalr and harmless for branches and jal.'},
 {id:'resmux', cls:'dp', st:'EX', name:'ResultMux', inst:'ResultMux', ent:'mux8', file:'rtl/core/datapath.vhd', poly:[[1150,335],[1180,350],[1180,530],[1150,545]],
  t:[[1153,353,'000','start','p'],[1153,393,'001','start','p'],[1153,433,'010','start','p'],[1153,473,'011','start','p'],[1153,513,'100','start','p'],[1146,393,'0','end','i'],[1165,562,'ResultMux','middle','i']],
  desc:'Picks the value an instruction will write back, already in EX: 000 alu_result_e, 001 zero (loads are filled in later, in WB), 010 pc_plus4_e (jal/jalr link), 011 imm_e (lui), 100 CSR rdata. Because the choice happens in EX, ex_result_m can be forwarded for every non-load result.'},
 {id:'pcsrc', cls:'core', st:'EX', name:'pc_src logic', inst:'pc_src', ent:'controller', file:'rtl/core/controller.vhd', rect:[850,90,160,110],
  t:[[930,108,'pc_src','middle','t'],[856,126,'taken = branch_e ∧','start','i'],[856,138,' (f3[2]⊕zero⊕f3[0])','start','i'],[856,150,' ∨ jump_e','start','i'],[856,168,'10 take_irq ∨ ecall','start','i'],[856,180,'11 mret_e · 01 taken','start','i']],
  desc:'Branch resolution in EX (concurrent statements in controller.vhd). taken = (branch_e and (funct3_e[2] xor zero xor funct3_e[0])) or jump_e. pc_src = 10 on take_irq or ecall_i (= ecall_e ∧ valid_e ∧ ¬take_irq), else 11 on mret_e, else 01 when taken, else 00. Any non-zero pc_src is a redirect and makes the hazard unit flush ID and EX.'},
 {id:'mis', cls:'core', st:'EX', name:'misaligned check', inst:'mis', ent:'controller', file:'rtl/core/controller.vhd', rect:[1060,90,160,110],
  t:[[1140,108,'mis','middle','t'],[1066,126,'mem_access_e ∧','start','i'],[1066,138,'half @ a[0]=1, or','start','i'],[1066,150,'word @ a[1:0]≠0','start','i'],[1066,168,'a = alu_result_e','start','i'],[1066,180,'size = funct3_e[1:0]','start','i'],[1066,192,'¬mis gates *_m','start','i']],
  desc:'Flags a misaligned halfword or word access from the address computed in EX. mis masks reg_write_m, mem_write_m and mem_read_m so the access has no effect. It does not trap; the core\'s misaligned output is left open in cpu.vhd.'},
 {id:'csrmux', cls:'dp', st:'EX', name:'csr_src_mux2', inst:'csr_src_mux2', ent:'mux2', file:'rtl/core/datapath.vhd', poly:[[900,812],[920,822],[920,858],[900,868]],
  t:[[903,828,'0','start','p'],[903,858,'1','start','p']],
  desc:'CSR write operand: 0 = fwd_a_e (rs1, for csrrw/csrrs/csrrc), 1 = uimm (rs1 field zero-extended, for the immediate forms). Select funct3_e[2].'},
 {id:'csr', cls:'dp', st:'EX', name:'csr', inst:'csr_inst', ent:'csr', file:'rtl/core/csr.vhd', rect:[960,805,220,95],
  t:[[966,843,'src','start','p'],[966,878,'pc','start','p'],[966,896,'addr','start','p'],[1174,828,'take_irq','end','p'],[1174,863,'rdata','end','p'],[1010,896,'mtvec','middle','p'],[1050,896,'mepc','middle','p'],[1100,850,'csr','middle','t'],[1100,863,'csr_inst · in EX','middle','i']],
  desc:'Machine-mode CSRs: mstatus 0x300 (MIE bit 3, MPIE bit 7), mie 0x304 (MEIE bit 11, MTIE bit 7), mtvec 0x305, mepc 0x341, mcause 0x342, mip 0x344 (MEIP bit 11, MTIP bit 7, read-only). Reads are combinational on addr = imm_e[11:0]; writes happen on the clock edge with op = funct3_e[1:0] (01 write, 10 set, 11 clear). take_irq = MIE ∧ ((irq ∧ valid_e ∧ MEIE) ∨ (mtip ∧ valid_e ∧ MTIE)). Priority at the edge: take_irq (mepc ← pc_e, mcause ← 0x8000000B external or 0x80000007 timer) > ecall (mepc ← pc_e, mcause ← 0x0000000B) > mret (MIE ← MPIE, MPIE ← 1) > CSR write. Both traps do MPIE ← MIE, MIE ← 0.'},
 // MEM
 {id:'dec', cls:'top', st:'MEM', name:'address decode', inst:'is_ram', ent:'cpu', file:'rtl/soc/cpu.vhd', rect:[1320,120,150,100],
  t:[[1395,138,'addr decode','middle','t'],[1326,156,'ram_we = mw ∧ is_ram','start','i'],[1326,170,'io_we  = mw ∧ a[31]','start','i'],[1326,184,'io_re  = mr ∧ a[31]','start','i'],[1326,198,'rom: ¬a[31] ∧ a[30]','start','i'],[1326,212,'is_io, is_rom → WB','start','i']],
  desc:'Top-level address decode in cpu.vhd. is_io = a[31], is_rom = ¬a[31] ∧ a[30], is_ram = neither. mem_write becomes ram_we (only for is_ram, so a store into the ROM range does nothing) and io_we; mem_read becomes io_re so the UART knows a load is reading RXDATA. is_io and is_rom are registered as is_io_w and is_rom_w, which pick the read data in WB with priority MMIO > ROM > RAM.'},
 {id:'sa', cls:'core', st:'MEM', name:'store_align', inst:'store_align_inst', ent:'store_align', file:'rtl/core/store_align.vhd', rect:[1320,355,80,60],
  t:[[1326,389,'wd','start','p'],[1394,379,'wd_out','end','p'],[1394,403,'be','end','p'],[1352,411,'store_align','middle','i']],
  desc:'Places store data in the right byte lanes. sb copies the byte to all four lanes, sh copies the halfword to both halves, sw passes through. be enables one lane for sb, two for an aligned sh, four for an aligned sw; misaligned sizes give be = 0000. Size comes from funct3_m[1:0], lane from alu_result_m[1:0]. Instantiated in core.vhd.'},
 {id:'ramB', cls:'top', st:'MEM', name:'ram (port B)', inst:'MEM', ent:'ram', file:'rtl/soc/ram.vhd', rect:[1420,330,100,90], clk:[1460,420],
  t:[[1426,354,'addr','start','p'],[1426,379,'wd','start','p'],[1426,404,'be','start','p'],[1514,354,'rd','end','p'],[1480,384,'ram','middle','t'],[1480,398,'port B · data','middle','i']],
  desc:'Data port of the shared RAM. Byte-lane write at the rising edge when ram_we and the index is inside DEPTH. The read is registered on the same edge (q_b), so a load\'s word appears on rd one cycle later, in WB. A write and a read of the same word on the same edge return the old word.'},
 {id:'romB', cls:'top', st:'MEM', name:'rom (port B)', inst:'BOOT_ROM', ent:'rom', file:'rtl/soc/rom.vhd, rtl/soc/boot_rom_pkg.vhd', rect:[1420,450,100,50], clk:[1436,500],
  t:[[1426,474,'addr','start','p'],[1514,474,'rd','end','p'],[1480,492,'boot rom','middle','t']],
  desc:'Data port of the boot ROM, so code running anywhere can read constants out of it (the loader\'s "WREN" and message strings live there). Synchronous like the RAM; the rom entity has no write port at all.'},
 {id:'mmio', cls:'top', st:'MEM', name:'mmio', inst:'mmio_inst', ent:'mmio', file:'rtl/soc/mmio.vhd', rect:[1420,530,150,180],
  t:[[1426,552,'addr','start','p'],[1426,570,'wd','start','p'],[1426,588,'be','start','p'],[1426,606,'re','start','p'],[1564,552,'rd','end','p'],[1539,666,'mmio','middle','t'],[1426,684,'mmio_inst · dev = a[11:8]','start','i'],[1426,698,'gpio hex uart → fpga_top','start','i']],
  desc:'MMIO bus at 0x8000_0000. in_range = addr[30:12] = 0, the device is addr[11:8] and each device sees reg = addr[7:2]: 0 gpio, 1 hex, 2 uart, 3 timer, 4 irqc; others read 0. rd is combinational from the selected device; cpu.vhd registers it as io_rd_w so it lines up with the RAM in WB. Internally gpio.irq and uart.rx_irq feed the irqc, whose irq goes to the CSR block with the timer\'s mtip. gpio_out, gpio_oe, hex_seg and uart_tx leave through cpu to fpga_top.'},
 {id:'gpio', cls:'top', st:'MEM', name:'gpio', inst:'gpio_inst', ent:'gpio', file:'rtl/soc/gpio.vhd', rect:[1460,560,50,26],
  t:[[1485,571,'gpio','middle','p'],[1485,582,'+0x000','middle','i']],
  desc:'STM32-style 32-bit port. +0x00 IDR (gpio_in, read only), +0x04 ODR, +0x08 DIR (gpio_oe), +0x10 SET (ODR |= wd), +0x14 CLR (ODR &= ~wd), +0x18 IMR, +0x1C RTSR, +0x20 FTSR, +0x24 PR. Each edge, an input whose rising (RTSR) or falling (FTSR) edge is enabled sets its PR bit; writing 1 to PR clears a bit, a new edge in the same cycle wins. irq = |(PR ∧ IMR) goes to irqc pending bit 0. All writes honour be per byte. On the board: SW → gpio_in[19:10], KEY1 → gpio_in[20], GPIO[10:0] ↔ bits 31:21, LEDR ← ODR[9:0].'},
 {id:'hexd', cls:'top', st:'MEM', name:'hex', inst:'hex_inst', ent:'hex', file:'rtl/soc/hex.vhd', rect:[1514,560,50,26],
  t:[[1539,571,'hex','middle','p'],[1539,582,'+0x100','middle','i']],
  desc:'Six 7-segment digits as raw segments, 8 bits per digit (bit 0 = a … bit 6 = g, bit 7 = dp). +0x00 HEX_LO = digits 3..0 (byte k = HEXk), +0x04 HEX_HI = digits 5..4 in bits 15:0. Writes honour be. Output seg[47:0] leaves as hex_seg; fpga_top inverts it because the DE10-Lite segments are active low.'},
 {id:'uart', cls:'top', st:'MEM', name:'uart', inst:'uart_inst', ent:'uart', file:'rtl/soc/uart.vhd', rect:[1460,590,50,26],
  t:[[1485,601,'uart','middle','p'],[1485,612,'+0x200','middle','i']],
  desc:'8N1 UART. +0x0 TXDATA: writing byte 0 while not busy loads {stop, data, start} into a 10-bit shift register and sets busy; writes while busy are dropped. +0x4 STATUS: bit 0 busy, 1 rx_valid, 2 overrun, 3 frame error. +0x8 RXDATA: reading it (re = io_re) clears rx_valid, ovr and ferr. +0xC DIV: bit period in clocks, reset (CLK_HZ + BAUD/2) / BAUD = 347. RX double-syncs the pin, waits div/2 after a falling edge to check the start bit, then samples each bit every div clocks. rx_irq = rx_valid now drives irqc pending bit 1.'},
 {id:'timer', cls:'top', st:'MEM', name:'timer', inst:'timer_inst', ent:'timer', file:'rtl/soc/timer.vhd', rect:[1514,590,50,26],
  t:[[1539,601,'timer','middle','p'],[1539,612,'+0x300','middle','i']],
  desc:'+0x0/+0x4 mtime low/high, +0x8/+0xC mtimecmp low/high (byte-enable writes). mtime counts every clock except when one of its halves is being written; mtimecmp resets to all ones. mtip = mtime ≥ mtimecmp goes to the CSR block as the timer interrupt (mip.MTIP, enabled by mie.MTIE).'},
 {id:'irqc', cls:'top', st:'MEM', name:'irqc', inst:'irqc_inst', ent:'irqc', file:'rtl/soc/irqc.vhd', rect:[1460,620,50,26],
  t:[[1485,631,'irqc','middle','p'],[1485,642,'+0x400','middle','i']],
  desc:'Interrupt controller for the external interrupt. +0x0 PENDING (read only) = {soft, uart rx_irq, gpio irq} in bits 2:0, +0x4 ENABLE bits 2:0, +0x8 SOFT bit 0 (software interrupt). Writes need be(0). irq = |(PENDING ∧ ENABLE), a level: each source is cleared at its origin (GPIO PR, UART RXDATA read, SOFT = 0). Declares a signal wr that is never used.'},
 // WB
 {id:'rdmux', cls:'top', st:'WB', name:'read_data mux', inst:'read_data', ent:'cpu (concurrent)', file:'rtl/soc/cpu.vhd', poly:[[1645,330],[1665,340],[1665,550],[1645,560]],
  desc:'read_data <= io_rd_w when is_io_w = 1, else rom_rd when is_rom_w = 1, else ram_rd. All three inputs were registered at the end of MEM, so the choice happens in WB.'},
 {id:'le', cls:'core', st:'WB', name:'load_ext', inst:'load_ext_inst', ent:'load_ext', file:'rtl/core/load_ext.vhd', rect:[1680,420,55,50],
  t:[[1686,449,'rd','start','p'],[1707,484,'load_ext','middle','i']],
  desc:'Extracts and extends loaded data in WB with funct3_w and addr_lo_w. byte_mux picks the byte by addr[1:0], half_word_mux the halfword by addr[1]. lb/lh sign-extend, lbu/lhu zero-extend (funct3[2] = 1), lw passes through.'},
 {id:'resw', cls:'dp', st:'WB', name:'result_w_mux2', inst:'result_w_mux2', ent:'mux2', file:'rtl/core/datapath.vhd', poly:[[1770,400],[1790,410],[1790,480],[1770,490]],
  t:[[1773,429,'1','start','p'],[1773,474,'0','start','p']],
  desc:'Final writeback value: 0 = ex_result_w, 1 = load data from load_ext. Select load_w. Its output result_w goes to the register file and to the 01 forwarding path, which is how a load reaches the instruction right behind it after the one-cycle stall.'},
 // board
 {id:'board', cls:'top', name:'fpga_top', inst:'cpu_inst', ent:'fpga_top', file:'rtl/soc/fpga_top.vhd', rect:[1650,836,232,96],
  t:[[1660,852,'fpga_top · DE10-Lite','start','t'],[1660,868,'pll_inst 50 → 40 MHz, reset sync','start','i'],[1660,880,'KEY0 ∨ ¬locked → rst (2 flops)','start','i'],[1660,892,'SW→in[19:10] KEY1→in[20]','start','i'],[1660,904,'LEDR ← out[9:0], HEX ← ¬hex_seg','start','i'],[1660,916,'GPIO34 = tx, GPIO35 = rx','start','i']],
  desc:'Board top level (Quartus TOP_LEVEL_ENTITY). pll_inst makes clk40 from MAX10_CLK1_50. rst_req = KEY(0) pressed or PLL not locked, synchronised through rst_s1/rst_s2. gpio_raw = GPIO(10:0) & KEY(1) & SW & 0000000000, synchronised through gpio_s1/gpio_s2 into gpio_in. LEDR = gpio_out(9:0); HEX0..5 = not hex_seg bytes; GPIO(i) for i = 0..10 drives gpio_out(21+i) when gpio_oe(21+i) = 1 (generate CONN); GPIO34 = uart_tx, GPIO35 = uart_rx. cpu_inst runs with MEM_DEPTH = 8192 and RESET_PC = 0x4000_0000.'},
 // hazard
 {id:'hz', cls:'hz', name:'hazard_unit', inst:'hazard_unit_inst', ent:'hazard_unit', file:'rtl/core/hazard.vhd', rect:[380,945,1360,82],
  t:[[392,992,'hazard_unit','start','t'],[500,992,'hazard_unit_inst','start','i'],
     [392,1008,'forward_x_e = 10 if reg_write_m ∧ rd_m = rsx_e ≠ 0 · else 01 if reg_write_w ∧ rd_w = rsx_e ≠ 0 · else 00','start','i'],
     [392,1021,'lw_stall = load_e ∧ rd_e ∈ {rs1_d, rs2_d} ∧ rd_e ≠ 0 ∧ ¬br_flush · br_flush = pc_src ≠ 00 · stall_f = stall_d = lw_stall · flush_d = br_flush · flush_e = br_flush ∨ lw_stall','start','i']],
  desc:'Purely combinational (entity hazard_unit in hazard.vhd). Forwarding: for each EX source register, take MEM if the instruction there writes it, else WB, else the register file; MEM wins because it is newer, x0 is never forwarded. Load-use: if the load in EX writes a register the instruction in ID reads, stall IF and ID one cycle and send a bubble into EX. Redirect: any pc_src ≠ 00 (including ecall) flushes IF/ID and ID/EX, and a redirect suppresses a stall in the same cycle.'},
];

/* ===================== NETS ===================== */
// k:'c' for control. st: stage that colours the net in simulation. act(s): active in snapshot s.
const isLoadW = s => s.vW && s.W.k === 'load';
const devAccess = (s, d) => s.vM && s.M.mem && (s.v.alu_result_m >>> 31) && ioDec(s.v.alu_result_m).inr && ioDec(s.v.alu_result_m).dev === d;
const NETS = [
 // ---- IF ----
 {id:'pc_next',w:32,st:'IF',d:'M80,480 H105 M98,480 V412 H175',dots:[[98,480]],lab:[[124,407,'pc_next']],from:'pcmux.y',to:['pcreg.next_pc','imux.d0'],act:s=>1,
  desc:'Next PC chosen by PCMux. Loaded into pc_reg at the rising edge unless stall_f holds it, and used as imem_addr so the memories start reading the next instruction on the same edge.'},
 {id:'pc',w:32,st:'IF',d:'M150,480 H170 M170,450 V625 H200 M170,560 H352 M170,450 H175',dots:[[170,480],[170,560]],lab:[[152,475,'pc'],[280,554,'pc']],from:'pcreg.pc',to:['imux.d1','add4.a','ifid.pc'],act:s=>1,
  desc:'Address of the instruction now in IF (pc_int). Goes to the +4 adder and IF/ID, and becomes imem_addr while stall_f holds the PC.'},
 {id:'imem_addr',w:32,st:'IF',d:'M195,435 H199 M199,418 V502 M199,418 H215 M199,502 H215',dots:[[199,435]],lab:[[211,462,'imem_addr','middle','bit','rot']],from:'imux.y',to:['ramA.addr_a','romA.addr_a'],act:s=>1,
  desc:'Instruction-port address: RESET_PC during reset, pc_next normally, pc during stall_f. RAM and ROM register it at the rising edge, so the word appears as instr_f in the next cycle, when the PC has caught up.'},
 {id:'ram_instr',w:32,st:'IF',d:'M310,418 H322',lab:[],from:'ramA.rd_a',to:['irom.d0'],act:s=>!s.v.is_rom_f,desc:'Word read from RAM port A at the last edge.'},
 {id:'rom_instr',w:32,st:'IF',d:'M310,502 H322',lab:[],from:'romA.rd_a',to:['irom.d1'],act:s=>!!s.v.is_rom_f,desc:'Word read from boot ROM port A at the last edge.'},
 {id:'is_rom_f',k:'c',w:1,st:'IF',d:'M331,409 V386',lab:[[345,381,'is_rom_f','end']],from:'cpu.is_rom_f (imem_addr[30] registered)',to:['irom.sel'],act:s=>!!s.v.is_rom_f,
  desc:'imem_addr bit 30, registered with the memories: 1 when the instruction now on rd_a came from the boot ROM.'},
 {id:'instr_f',w:32,st:'IF',d:'M340,480 H352',lab:[],from:'irom.y',to:['ifid.instr'],act:s=>1,
  desc:'Instruction at pc, from RAM or ROM (cpu signal instr).'},
 {id:'pc_plus4',w:32,st:'IF',d:'M250,650 H352 M270,650 V705 H40 V525 H50',dots:[[270,650]],lab:[[280,644,'pc_plus4'],[150,699,'pc_plus4 → PCMux.00','middle']],from:'add4.y',to:['pcmux.d0','ifid.pc4'],act:s=>1,
  desc:'pc + 4. The default next PC, and carried down the pipe as the jal/jalr link value.'},
 {id:'pc_target',w:32,st:'EX',d:'M1090,650 H1225 V268 H18 V495 H50',lab:[[1096,644,'pc_target'],[600,263,'pc_target → PCMux.01']],from:'clr0.y',to:['pcmux.d1'],act:s=>s.v.pc_src===1,
  desc:'Branch or jump destination computed in EX, with bit 0 cleared. Selected when pc_src = 01.'},
 {id:'mtvec',w:32,st:'EX',d:'M1010,900 V912 H34 V465 H50',lab:[[600,909,'mtvec → PCMux.10']],from:'csr.mtvec',to:['pcmux.d2'],act:s=>s.v.pc_src===2,
  desc:'Trap vector base from the mtvec CSR (low two bits forced to 0). Selected when an interrupt is taken or ecall executes.'},
 {id:'mepc',w:32,st:'EX',d:'M1040,900 V920 H26 V435 H50',lab:[[600,932,'mepc → PCMux.11']],from:'csr.mepc',to:['pcmux.d3'],act:s=>s.v.pc_src===3,
  desc:'Return address saved on trap entry. Selected by mret.'},
 {id:'pc_src',k:'c',w:2,st:'EX',d:'M930,90 V45 H65 V427 M1165,945 V932',lab:[[935,42,'pc_src → PCMux, hazard'],[70,410,'pc_src']],from:'pcsrc.pc_src',to:['pcmux.sel','hz.pc_src_e'],act:s=>s.v.pc_src!==0,
  desc:'Next-PC select: 00 pc+4, 01 pc_target, 10 mtvec (interrupt or ecall), 11 mepc. Non-zero means a redirect, which flushes IF/ID and ID/EX.'},
 // ---- ID ----
 {id:'instr_d',w:32,st:'ID',d:'M368,480 H400 M400,225 V770 M400,225 H420 M400,695 H440',dots:[[400,480],[400,330],[400,370],[400,695],[400,740],[400,755]],lab:[[404,500,'instr_d'],[405,691,'31:7','start','bit']],from:'ifid.instr',to:['cu.instr','ext.instr'],act:s=>s.vD,
  desc:'Instruction in decode. Bit fields go to the decoder, the register file read addresses, the immediate generator and the ID/EX register.'},
 {id:'rs1_d',w:5,st:'ID',d:'M400,330 H440 M400,740 H752 M500,945 V932',lab:[[405,326,'19:15','start','bit'],[620,736,'rs1_d']],from:'ifid.instr[19:15]',to:['rf.ra1','idex.rs1','hz.rs1_d'],act:s=>s.vD&&s.D.r1,
  desc:'Source register 1 field instr_d[19:15]. Read address 1, compared by the hazard unit for load-use, and registered as rs1_e.'},
 {id:'rs2_d',w:5,st:'ID',d:'M400,370 H440 M400,755 H752 M550,945 V932',lab:[[405,366,'24:20','start','bit'],[620,751,'rs2_d']],from:'ifid.instr[24:20]',to:['rf.ra2','idex.rs2','hz.rs2_d'],act:s=>s.vD&&s.D.r2,
  desc:'Source register 2 field instr_d[24:20]. Compared for load-use for every format, including I-type where these bits belong to the immediate.'},
 {id:'rd_d',w:5,st:'ID',d:'M400,770 H752',lab:[[405,766,'11:7','start','bit'],[620,766,'rd_d']],from:'ifid.instr[11:7]',to:['idex.rd'],act:s=>s.vD&&s.D.wr,
  desc:'Destination register field instr_d[11:7], carried to EX, MEM and WB.'},
 {id:'rd1',w:32,st:'ID',d:'M600,330 H752',lab:[[650,324,'rd1']],from:'rf.rd1',to:['idex.rd1'],act:s=>s.vD&&s.D.r1,desc:'Register file value of rs1.'},
 {id:'rd2',w:32,st:'ID',d:'M600,435 H752',lab:[[650,429,'rd2']],from:'rf.rd2',to:['idex.rd2'],act:s=>s.vD&&s.D.r2,desc:'Register file value of rs2.'},
 {id:'imm_ext',w:32,st:'ID',d:'M600,685 H752',lab:[[650,679,'imm_ext']],from:'ext.imm_ext',to:['idex.imm'],act:s=>s.vD&&s.D.imm,desc:'Sign-extended immediate for the instruction in ID.'},
 {id:'pc_d',w:32,st:'ID',d:'M368,560 H752',lab:[[650,554,'pc_d']],from:'ifid.pc',to:['idex.pc'],act:s=>s.vD,desc:'PC of the instruction in decode (pc_int_d).'},
 {id:'pc_plus4_d',w:32,st:'ID',d:'M368,650 H752',lab:[[650,644,'pc_plus4_d']],from:'ifid.pc4',to:['idex.pc4'],act:s=>s.vD,desc:'PC + 4 of the instruction in decode.'},
 {id:'valid_d',k:'c',w:1,st:'ID',d:'M368,715 H385 M735,200 H752',lab:[[340,719,'1','end'],[371,729,'valid_d'],[731,196,'valid_d','end']],from:'ifid.valid',to:['idex.valid'],act:s=>s.vD,
  desc:'1 when ID holds a real instruction; 0 after reset or a flush. Becomes valid_e, which gates illegal, ecall and both interrupt inputs of the CSR block.'},
 {id:'ctl_d',k:'c',w:0,st:'ID',d:'M620,150 H752',lab:[[626,144,'decoded ctl']],from:'cu.*',to:['idex.ctl'],act:s=>s.vD,
  desc:'Bundle of decoded control signals for the instruction in ID: reg_write, result_src, mem_write, mem_access, branch, jump, jalr, alu_op, alu_src, alu_src_a, csr_we, mret, ecall, illegal.'},
 {id:'imm_src',k:'c',w:3,st:'ID',d:'M620,215 H645 M520,712 V728',lab:[[648,218,'imm_src'],[526,726,'imm_src']],from:'cu.imm_src',to:['ext.imm_src'],act:s=>s.vD&&s.D.imm,
  desc:'Immediate format: 000 I, 001 S, 010 B, 011 J, 100 U. Not pipelined; used in ID only.'},
 // ---- WB (drawn back to ID) ----
 {id:'result_w',w:32,st:'WB',d:'M1790,445 H1820 V280 H425 V450 H440',lab:[[1824,462,'result_w'],[600,276,'result_w → regfile.wd, fwd 01']],from:'resw.y',to:['rf.wd','fwdA.d1','fwdB.d1'],act:s=>s.v.reg_write_w,
  desc:'Value written back to the register file on the falling edge, also forwarded to EX on the 01 path. For a load this is the data that just came out of load_ext.'},
 {id:'result_w_fwd',name:'result_w',w:32,st:'WB',d:'M790,280 V455 H810 M790,350 H810',dots:[[790,280],[790,350]],lab:[],from:'resw.y',to:['fwdA.d1','fwdB.d1'],act:s=>s.v.forward_a_e===1||s.v.forward_b_e===1,desc:''},
 {id:'rd_w',w:5,st:'WB',d:'M1606,770 H1650 M420,410 H440 M1620,945 V932',lab:[[1610,766,'rd_w'],[1654,766,'→ regfile.wa']],from:'memwb.rd',to:['rf.wa','hz.rd_w'],act:s=>s.v.reg_write_w,desc:'Destination register of the instruction in WB.'},
 {id:'reg_write_w',k:'c',w:1,st:'WB',d:'M1606,104 H1640 M526,296 V310 M1690,945 V932',lab:[[1610,98,'reg_write_w'],[530,304,'we']],from:'memwb.reg_write',to:['rf.we','hz.reg_write_w'],act:s=>s.v.reg_write_w,
  desc:'Register-file write enable (the controller\'s reg_write output). Already masked by mis and take_irq when it entered EX/MEM.'},
 {id:'ram_rd',w:32,st:'WB',d:'M1520,350 H1590 M1606,350 H1645',lab:[[1526,344,'ram_rd']],from:'ramB.rd (q_b)',to:['rdmux.d0'],act:s=>isLoadW(s)&&!s.v.is_io_w&&!s.v.is_rom_w,
  desc:'RAM port B output. Registered inside the RAM on the edge that ends MEM, so it carries the word for the load now in WB.'},
 {id:'rom_rd',w:32,st:'WB',d:'M1520,470 H1590 M1606,470 H1645',lab:[[1526,464,'rom_rd']],from:'romB.rd (q_b)',to:['rdmux.d1'],act:s=>isLoadW(s)&&!s.v.is_io_w&&!!s.v.is_rom_w,
  desc:'Boot ROM port B output, registered like the RAM.'},
 {id:'io_rd_w',w:32,st:'WB',d:'M1606,548 H1645',lab:[[1608,562,'io_rd_w','start','bit']],from:'memwb.io_rd_w',to:['rdmux.d2'],act:s=>isLoadW(s)&&!!s.v.is_io_w,
  desc:'MMIO read value registered in cpu.vhd (io_rd_w <= io_rd), so MMIO loads arrive in WB like RAM loads.'},
 {id:'is_rom_w',k:'c',w:1,st:'WB',d:'M1606,322 H1655 V335',lab:[[1610,317,'is_rom_w','start','bit']],from:'memwb.is_rom_w',to:['rdmux.sel'],act:s=>isLoadW(s)&&!!s.v.is_rom_w,desc:'is_rom (¬a[31] ∧ a[30]) registered: the load in WB read the boot ROM.'},
 {id:'is_io_w',k:'c',w:1,st:'WB',d:'M1606,580 H1655 V555',lab:[[1610,593,'is_io_w','start','bit']],from:'memwb.is_io_w',to:['rdmux.sel'],act:s=>isLoadW(s)&&!!s.v.is_io_w,desc:'is_io (a[31]) registered: the load in WB read MMIO. Wins over is_rom_w.'},
 {id:'read_data',w:32,st:'WB',d:'M1665,445 H1680',lab:[],from:'rdmux.y',to:['le.rd'],act:isLoadW,desc:'Raw 32-bit load word from RAM, ROM or MMIO.'},
 {id:'funct3_w',k:'c',w:3,st:'WB',d:'M1606,700 H1625 M1695,405 V420',lab:[[1629,703,'funct3_w','start','bit'],[1691,402,'f3','end','bit']],from:'memwb.funct3_w',to:['le.funct3'],act:isLoadW,desc:'funct3 of the instruction in WB: load size and signedness for load_ext.'},
 {id:'addr_lo_w',k:'c',w:2,st:'WB',d:'M1606,720 H1625 M1720,405 V420',lab:[[1629,723,'addr_lo_w','start','bit'],[1724,402,'a[1:0]','start','bit']],from:'memwb.addr_lo_w',to:['le.addr_lo'],act:isLoadW,desc:'Low two address bits of the load in WB: which byte or halfword to extract.'},
 {id:'load_data',w:32,st:'WB',d:'M1735,445 H1750 V425 H1770',lab:[],from:'le.read_data',to:['resw.d1'],act:isLoadW,desc:'Loaded value after byte/halfword extraction and extension.'},
 {id:'ex_result_w',w:32,st:'WB',d:'M1606,620 H1760 V470 H1770',lab:[[1610,614,'ex_result_w']],from:'memwb.res',to:['resw.d0'],act:s=>s.vW&&s.W.wr&&s.W.k!=='load',desc:'ResultMux value of the instruction in WB (everything except loads).'},
 {id:'load_w',k:'c',w:1,st:'WB',d:'M1606,236 H1780 V405',lab:[[1610,232,'load_w']],from:'memwb.load_w',to:['resw.sel'],act:s=>!!s.v.load_w,desc:'Instruction in WB is a load; select load_data.'},
 // ---- EX ----
 {id:'rd1_e',w:32,st:'EX',d:'M768,330 H810',lab:[[771,324,'rd1_e']],from:'idex.rd1',to:['fwdA.d0'],act:s=>s.vE&&s.E.r1,desc:'rs1 value read in ID, before forwarding.'},
 {id:'rd2_e',w:32,st:'EX',d:'M768,435 H810',lab:[[771,429,'rd2_e']],from:'idex.rd2',to:['fwdB.d0'],act:s=>s.vE&&s.E.r2,desc:'rs2 value read in ID, before forwarding.'},
 {id:'fwd_a_e',w:32,st:'EX',d:'M840,362 H900 M852,362 V825 H900 M852,635 H900',dots:[[852,362],[852,635]],lab:[[856,357,'fwd_a_e']],from:'fwdA.y',to:['srcA.d0','tbase.d1','csrmux.d0'],act:s=>s.vE&&s.E.r1,
  desc:'rs1 after forwarding: the correct, newest value of rs1 for the instruction in EX.'},
 {id:'fwd_b_e',w:32,st:'EX',d:'M840,467 H900 M864,467 V720 H1242',dots:[[864,467]],lab:[[868,462,'fwd_b_e'],[1080,714,'fwd_b_e → write_data_m']],from:'fwdB.y',to:['srcB.d0','exmem.write_data'],act:s=>s.vE&&s.E.r2,
  desc:'rs2 after forwarding. ALU operand B for R-type and branches, and the store data.'},
 {id:'src_a',w:32,st:'EX',d:'M925,378 H960',lab:[[927,372,'src_a']],from:'srcA.y',to:['alu.a'],act:s=>s.vE&&s.E.alu,desc:'ALU operand A.'},
 {id:'mux_y',w:32,st:'EX',d:'M925,488 H960',lab:[[927,482,'mux_y']],from:'srcB.y',to:['alu.b'],act:s=>s.vE&&s.E.alu,desc:'ALU operand B (rs2 or immediate).'},
 {id:'pc_e',w:32,st:'EX',d:'M768,560 H888 V392 H900 M888,560 V605 H900 M935,875 H960',dots:[[888,560]],lab:[[771,554,'pc_e'],[932,878,'pc_e','end']],from:'idex.pc',to:['srcA.d1','tbase.d0','csr.pc'],act:s=>s.vE&&(s.E.k==='auipc'||s.E.k==='branch'||s.E.k==='jal')||s.v.take_irq||s.v.ecall,
  desc:'PC of the instruction in EX. Used by auipc, as the branch/jal target base, and saved as mepc when an interrupt is taken or ecall executes.'},
 {id:'pc_plus4_e',w:32,st:'EX',d:'M768,650 H800 M1120,430 H1150',lab:[[771,644,'pc_plus4_e'],[1117,433,'pc+4_e','end']],from:'idex.pc4',to:['resmux.d2'],act:s=>s.vE&&(s.E.k==='jal'||s.E.k==='jalr'),desc:'Link value for jal/jalr (ResultMux 010).'},
 {id:'imm_e',w:32,st:'EX',d:'M768,685 H960 M876,685 V505 H900 M1120,470 H1150 M935,893 H960',dots:[[876,685]],lab:[[771,679,'imm_e'],[1117,473,'imm_e','end'],[932,896,'imm_e[11:0]','end']],from:'idex.imm',to:['srcB.d1','pct.b','resmux.d3','csr.addr'],act:s=>s.vE&&s.E.imm,
  desc:'Immediate of the instruction in EX. ALU operand B, target offset, lui result (ResultMux 011) and, for CSR instructions, the CSR address in bits 11:0.'},
 {id:'rs1_e',w:5,st:'EX',d:'M768,740 H795 M960,945 V932',lab:[[798,743,'rs1_e']],from:'idex.rs1',to:['hz.rs1_e'],act:s=>s.vE&&s.E.r1,desc:'rs1 of the instruction in EX, for forwarding compares. Also the uimm for csrr*i.'},
 {id:'rs2_e',w:5,st:'EX',d:'M768,755 H795 M1010,945 V932',lab:[[798,758,'rs2_e']],from:'idex.rs2',to:['hz.rs2_e'],act:s=>s.vE&&s.E.r2,desc:'rs2 of the instruction in EX, for forwarding compares.'},
 {id:'rd_e',w:5,st:'EX',d:'M768,770 H1242 M1060,945 V932',lab:[[1000,766,'rd_e']],from:'idex.rd',to:['exmem.rd','hz.rd_e'],act:s=>s.vE&&s.E.wr,desc:'Destination register of the instruction in EX. The hazard unit compares it with rs1_d/rs2_d for load-use.'},
 {id:'uimm',w:32,st:'EX',d:'M875,855 H900',lab:[[872,858,'uimm','end']],from:'idex.rs1 (zero-ext)',to:['csrmux.d1'],act:s=>s.vE&&s.E.k==='csri',desc:'rs1_e zero-extended to 32 bits, the operand of csrrwi/csrrsi/csrrci.'},
 {id:'csr_src',w:32,st:'EX',d:'M920,840 H960',lab:[],from:'csrmux.y',to:['csr.src'],act:s=>s.vE&&(s.E.k==='csr'||s.E.k==='csri'),desc:'CSR write operand.'},
 {id:'alu_result_e',w:32,st:'EX',d:'M1030,430 H1060 V350 H1150 M1060,430 V560 H1242 M1140,212 V200',dots:[[1060,430]],lab:[[1066,422,'alu_result_e'],[1144,224,'alu_result_e[1:0]']],from:'alu.result',to:['resmux.d0','exmem.alu','mis.addr_lo'],act:s=>s.vE&&s.E.alu,
  desc:'ALU output. Result for arithmetic, address for loads and stores, and its low two bits feed the misaligned check.'},
 {id:'zero',k:'c',w:1,st:'EX',d:'M995,347 V322 M960,200 V215',lab:[[999,330,'zero'],[964,226,'zero']],from:'alu.zero',to:['pcsrc.zero'],act:s=>s.vE&&s.E.k==='branch',desc:'ALU result is zero. With funct3 it decides whether a branch is taken.'},
 {id:'target_base',w:32,st:'EX',d:'M925,620 H960',lab:[],from:'tbase.y',to:['pct.a'],act:s=>s.vE&&['branch','jal','jalr'].includes(s.E.k),desc:'pc_e for branches and jal, rs1 for jalr.'},
 {id:'target_sum',w:32,st:'EX',d:'M1010,650 H1030',lab:[],from:'pct.y',to:['clr0.a'],act:s=>s.vE&&['branch','jal','jalr'].includes(s.E.k),desc:'target_base + imm_e before bit 0 is cleared.'},
 {id:'ex_result_e',w:32,st:'EX',d:'M1180,440 H1210 V320 H1242',lab:[[1217,400,'ex_result_e','middle','bit','rot']],from:'resmux.y',to:['exmem.res'],act:s=>s.vE&&s.E.wr,desc:'Value this instruction will write back (except loads), chosen in EX.'},
 {id:'rdata',w:32,st:'EX',d:'M1180,860 H1200 M1120,510 H1150',lab:[[1203,863,'rdata'],[1117,513,'rdata','end']],from:'csr.rdata',to:['resmux.d4'],act:s=>s.vE&&(s.E.k==='csr'||s.E.k==='csri'),desc:'Old CSR value read at imm_e[11:0]; csrr* writes it to rd.'},
 {id:'take_irq',k:'c',w:1,st:'EX',d:'M1180,825 H1200 M880,200 V215',lab:[[1203,828,'take_irq'],[880,226,'take_irq','middle']],from:'csr.take_irq',to:['pcsrc.take_irq','exmem.(mask)'],act:s=>s.v.take_irq,
  desc:'Interrupt taken this cycle (external or timer). Forces pc_src = 10, cancels the instruction in EX (masks reg_write_m, mem_write_m, mem_read_m, csr_we, mret, ecall) and makes the CSR block save mepc and mcause.'},
 {id:'ecall',k:'c',w:1,st:'EX',d:'M768,184 H850 M970,790 V805',lab:[[771,180,'ecall_e'],[966,797,'ecall','end']],from:'controller.ecall_i (ecall_e ∧ valid_e ∧ ¬take_irq)',to:['pcsrc.ecall','csr.ecall'],act:s=>s.v.ecall,
  desc:'ecall in EX, gated by valid_e and masked by take_irq. Selects pc_src = 10 (mtvec) and makes the CSR block save mepc = pc_e and mcause = 0x0000000B. Also a core output, left open in cpu.vhd.'},
 {id:'irq',k:'c',w:1,st:'MEM',d:'M1500,710 V722 M1130,790 V805',lab:[[1504,724,'irq'],[1134,799,'irq']],from:'irqc.irq',to:['csr.irq'],act:s=>s.v.irq,
  desc:'External interrupt from the irqc: |(PENDING ∧ ENABLE), with GPIO, UART RX and the software bit as sources. The datapath ANDs it with valid_e before the CSR block, so it is only taken on a real instruction in EX.'},
 {id:'mtip',k:'c',w:1,st:'MEM',d:'M1540,710 V722 M1165,790 V805',lab:[[1544,724,'mtip'],[1169,799,'mtip']],from:'timer.mtip',to:['csr.mtip'],act:s=>s.v.mtip,
  desc:'Timer interrupt pending, mtime ≥ mtimecmp. ANDed with valid_e in the datapath, shown in mip bit 7, taken when mie.MTIE and mstatus.MIE are set (mcause 0x80000007). Software clears it by moving mtimecmp ahead of mtime.'},
 {id:'csr_we',k:'c',w:1,st:'EX',d:'M990,790 V805',lab:[[994,799,'csr_we']],from:'idex.csr_we (∧¬take_irq)',to:['csr.we'],act:s=>s.v.csr_we,desc:'CSR write enable from the ID/EX control register, masked by take_irq. csrrs/csrrc with rs1 = x0 do not write.'},
 {id:'mret',k:'c',w:1,st:'EX',d:'M1035,790 V805',lab:[[1039,799,'mret']],from:'idex.mret (∧¬take_irq)',to:['csr.mret'],act:s=>s.v.mret,desc:'mret in EX, masked by take_irq. Restores MIE from MPIE.'},
 {id:'mret_e',k:'c',w:1,st:'EX',d:'M768,164 H850',lab:[[771,160,'mret_e']],from:'idex.mret',to:['pcsrc.mret_e'],act:s=>s.vE&&s.E.k==='mret',desc:'Unmasked mret in EX; selects pc_src = 11 unless an interrupt wins.'},
 {id:'funct3_e',k:'c',w:3,st:'EX',d:'M1080,790 V805 M910,800 V817',lab:[[1084,799,'f3_e'],[906,806,'f3[2]','end']],from:'idex.funct3',to:['csr.op','csrmux.sel','pcsrc.funct3','mis.size'],act:s=>s.vE&&(s.E.k==='csr'||s.E.k==='csri'),desc:'funct3 of the instruction in EX. CSR op is bits 1:0, bit 2 picks the immediate form; branches and the misaligned check also use it.'},
 {id:'branch_e',k:'c',w:1,st:'EX',d:'M768,104 H850',lab:[[771,100,'branch_e']],from:'idex.branch',to:['pcsrc.branch'],act:s=>s.vE&&s.E.k==='branch',desc:'Instruction in EX is a conditional branch.'},
 {id:'jump_e',k:'c',w:1,st:'EX',d:'M768,124 H850',lab:[[771,120,'jump_e']],from:'idex.jump',to:['pcsrc.jump'],act:s=>s.vE&&(s.E.k==='jal'||s.E.k==='jalr'),desc:'Instruction in EX is jal or jalr (always taken).'},
 {id:'load_e',k:'c',w:1,st:'EX',d:'M768,225 H790 M1110,945 V932',lab:[[793,228,'load_e']],from:'idex.result_src (=001)',to:['hz.load_e'],act:s=>s.v.load_e,desc:'Instruction in EX is a load (result_src_e = 001). Used for the load-use stall.'},
 {id:'alu_op_e',k:'c',w:4,st:'EX',d:'M995,513 V540',lab:[[995,551,'alu_op_e','middle']],from:'idex.alu_op',to:['alu.alu_control'],act:s=>s.vE&&s.E.alu,desc:'ALU operation, see the alu block for the encoding.'},
 {id:'alu_src_e',k:'c',w:1,st:'EX',d:'M912,440 V457',lab:[[916,446,'alu_src_e']],from:'idex.alu_src',to:['srcB.sel'],act:s=>s.vE&&s.E.alu,desc:'ALU B select: 0 rs2, 1 immediate.'},
 {id:'alu_src_a_e',k:'c',w:1,st:'EX',d:'M912,330 V347',lab:[[916,326,'alu_src_a_e']],from:'idex.alu_src_a',to:['srcA.sel'],act:s=>s.vE&&s.E.k==='auipc',desc:'ALU A select: 0 rs1, 1 pc (auipc).'},
 {id:'jalr_e',k:'c',w:1,st:'EX',d:'M912,580 V597',lab:[[916,586,'jalr_e']],from:'idex.jalr',to:['tbase.sel'],act:s=>s.vE&&s.E.k==='jalr',desc:'Target base select: 0 pc_e, 1 rs1.'},
 {id:'result_src_e',k:'c',w:3,st:'EX',d:'M1165,322 V342',lab:[[1165,316,'result_src_e','middle']],from:'idex.result_src',to:['resmux.sel'],act:s=>s.vE&&s.E.wr,desc:'000 ALU, 001 load, 010 pc+4, 011 imm, 100 CSR.'},
 {id:'ctl_e',k:'c',w:0,st:'EX',d:'M768,245 H1242',lab:[[1100,241,'ctl_e → EX/MEM']],from:'idex.ctl',to:['exmem.ctl'],act:s=>s.vE,desc:'reg_write_e, mem_write_e, result_src_e and funct3_e passing into the EX/MEM control register.'},
 {id:'mis',k:'c',w:1,st:'EX',d:'M1220,145 H1242',lab:[[1222,140,'mis']],from:'mis.mis',to:['exmem.(mask)'],act:s=>s.v.mis,desc:'Misaligned access detected in EX; masks the writes and the read strobe of this instruction.'},
 {id:'forward_a_e',k:'c',w:2,st:'EX',d:'M825,300 V322 M800,945 V932',lab:[[829,310,'forward_a_e']],from:'hz.forward_a_e',to:['fwdA.sel'],act:s=>s.v.forward_a_e!==0,desc:'Forwarding select for operand A: 00 register file, 01 WB, 10 MEM.'},
 {id:'forward_b_e',k:'c',w:2,st:'EX',d:'M825,508 V528 M880,945 V932',lab:[[825,539,'forward_b_e','middle']],from:'hz.forward_b_e',to:['fwdB.sel'],act:s=>s.v.forward_b_e!==0,desc:'Forwarding select for operand B.'},
 {id:'flush_e',k:'c',w:1,st:'EX',d:'M760,250 V262 M720,945 V932',lab:[[764,261,'flush_e']],from:'hz.flush_e',to:['idex.clr(ctl)'],act:s=>s.v.flush_e,desc:'Clears the ID/EX control register at the next edge, inserting a bubble. Raised on any redirect or a load-use stall.'},
 // ---- MEM ----
 {id:'ex_result_m',w:32,st:'MEM',d:'M1258,320 H1590',lab:[[1300,314,'ex_result_m']],from:'exmem.res',to:['memwb.res','fwdA.d2','fwdB.d2'],act:s=>s.vM&&s.M.wr&&s.M.k!=='load',desc:'ResultMux value of the instruction in MEM. Forwarded to EX on the 10 path; 0 for loads, whose data only exists in WB.'},
 {id:'ex_result_m_fwd',name:'ex_result_m',w:32,st:'MEM',d:'M1280,320 V292 H798 V475 H810 M798,370 H810',dots:[[1280,320],[798,370]],lab:[[1000,288,'ex_result_m → fwd 10']],from:'exmem.res',to:['fwdA.d2','fwdB.d2'],act:s=>s.v.forward_a_e===2||s.v.forward_b_e===2,desc:''},
 {id:'alu_result_m',w:32,st:'MEM',d:'M1258,560 H1290 M1290,350 V735 H1590 M1290,350 H1420 M1290,470 H1420 M1290,548 H1420 M1380,350 V355',dots:[[1290,560],[1290,470],[1290,548],[1380,350]],lab:[[1296,646,'alu_result_m'],[1296,658,'= cpu.alu_result'],[1500,749,'a[31:30], a[1:0] → WB']],from:'exmem.alu',to:['ramB.addr','romB.addr','mmio.addr','sa.addr_lo','dec.a31','memwb.is_io/is_rom/addr_lo'],act:s=>s.vM&&s.M.mem,
  desc:'Memory address (the ALU result of the instruction in MEM, cpu signal alu_result). Goes to RAM, ROM and MMIO at once; bit 31 picks MMIO, bit 30 the ROM, bits 1:0 the byte lane. The decode and bits 1:0 are registered into WB to steer and extract the read data.'},
 {id:'write_data_m',w:32,st:'MEM',d:'M1258,720 H1280 M1306,385 H1320',lab:[[1262,749,'write_data_m']],from:'exmem.write_data',to:['sa.wd'],act:s=>s.vM&&s.M.k==='store',desc:'Store data (forwarded rs2) before lane alignment.'},
 {id:'wd_out',w:32,st:'MEM',d:'M1400,375 H1420 M1405,566 H1420',lab:[[1402,569,'wd_out','end','bit']],from:'sa.wd_out',to:['ramB.wd','mmio.wd'],act:s=>s.vM&&s.M.k==='store',desc:'Store data replicated into the byte lanes (cpu write_data).'},
 {id:'be',w:4,st:'MEM',d:'M1400,400 H1420 M1405,584 H1420',lab:[[1402,587,'be','end','bit']],from:'sa.be',to:['ramB.be','mmio.be'],act:s=>s.vM&&s.M.k==='store',desc:'Byte enables for the store.'},
 {id:'io_rd',w:32,st:'MEM',d:'M1570,548 H1590',lab:[],from:'mmio.rd',to:['memwb.io_rd_w'],act:s=>s.vM&&s.M.k==='load'&&!!(s.v.alu_result_m>>>31),desc:'Combinational read value of the selected MMIO register, registered into io_rd_w at the edge.'},
 {id:'rd_m',w:5,st:'MEM',d:'M1258,770 H1590 M1320,945 V932',lab:[[1300,766,'rd_m']],from:'exmem.rd',to:['memwb.rd','hz.rd_m'],act:s=>s.vM&&s.M.wr,desc:'Destination register of the instruction in MEM.'},
 {id:'reg_write_m',k:'c',w:1,st:'MEM',d:'M1258,104 H1590 M1400,945 V932',lab:[[1262,98,'reg_write_m']],from:'exmem.reg_write',to:['memwb.reg_write','hz.reg_write_m'],act:s=>s.v.reg_write_m,desc:'Instruction in MEM will write a register.'},
 {id:'mem_write',k:'c',w:1,st:'MEM',d:'M1258,160 H1320',lab:[[1262,155,'mem_write']],from:'exmem.mem_write',to:['dec.mem_write'],act:s=>s.v.mem_write,desc:'Store in MEM (already masked by mis and take_irq when it left EX).'},
 {id:'mem_read',k:'c',w:1,st:'MEM',d:'M1258,190 H1320',lab:[[1262,186,'mem_read']],from:'exmem.mem_read',to:['dec.mem_read'],act:s=>s.v.mem_read,desc:'Load in MEM (mem_read_m = result_src_e = 001 ∧ ¬mis ∧ ¬take_irq). It turns into io_re for the UART.'},
 {id:'ram_we',k:'c',w:1,st:'MEM',d:'M1500,420 V435 M1470,156 H1490',lab:[[1504,433,'ram_we'],[1493,159,'ram_we']],from:'dec.ram_we',to:['ramB.we'],act:s=>s.v.ram_we,desc:'RAM write enable: mem_write ∧ is_ram (neither MMIO nor ROM).'},
 {id:'io_we',k:'c',w:1,st:'MEM',d:'M1500,515 V530 M1470,170 H1490',lab:[[1504,513,'io_we'],[1493,173,'io_we']],from:'dec.io_we',to:['mmio.we'],act:s=>s.v.io_we,desc:'MMIO write enable: mem_write and a[31] = 1.'},
 {id:'io_re',k:'c',w:1,st:'MEM',d:'M1405,602 H1420 M1470,184 H1490',lab:[[1402,605,'io_re','end','bit'],[1493,187,'io_re']],from:'dec.io_re',to:['mmio.re','uart.re'],act:s=>s.v.io_re,desc:'MMIO read strobe: mem_read and a[31] = 1. Only the UART uses it, to clear rx_valid when RXDATA is read.'},
 {id:'funct3_m',k:'c',w:3,st:'MEM',d:'M1258,125 H1274 M1340,415 V428',lab:[[1277,128,'f3_m'],[1344,436,'f3_m']],from:'exmem.funct3',to:['sa.size','memwb.funct3_w'],act:s=>s.vM&&s.M.mem,desc:'Access size and signedness: used by store_align now and by load_ext one cycle later.'},
 {id:'load_m',k:'c',w:1,st:'MEM',d:'M1258,236 H1590',lab:[[1300,232,'load_m = (result_src_m = 001)']],from:'exmem.result_src (=001)',to:['memwb.load_w'],act:s=>s.v.load_m,desc:'Instruction in MEM is a load; registered as load_w to pick load_data in WB.'},
 // ---- board pins (mmio ↔ fpga_top through cpu) ----
 {id:'gpio_in',w:32,st:'MEM',d:'M1650,850 H1430 V710',lab:[[1560,846,'gpio_in']],from:'board.gpio_s2',to:['mmio.gpio_in','gpio.gpio_in'],act:s=>devAccess(s,0)&&s.M.k==='load'||s.v.key_edge,
  desc:'gpio_in[31:0] = GPIO(10:0) & KEY(1) & SW & 0000000000, through two synchroniser flops in fpga_top. Read as GPIO IDR; edges on it set PR bits through RTSR/FTSR.'},
 {id:'gpio_out',w:32,st:'MEM',d:'M1445,710 V862 H1650',lab:[[1560,858,'gpio_out']],from:'gpio.odr',to:['board.LEDR, GPIO'],act:s=>devAccess(s,0)&&s.M.k==='store',
  desc:'GPIO ODR. Bits 9:0 drive LEDR; bits 31:21 drive GPIO(10:0) where the matching DIR bit is 1.'},
 {id:'gpio_oe',w:32,st:'MEM',d:'M1460,710 V874 H1650',lab:[[1560,870,'gpio_oe']],from:'gpio.dir',to:['board.GPIO tristate'],act:s=>devAccess(s,0)&&s.M.k==='store',
  desc:'GPIO DIR: output enable per bit. fpga_top only uses bits 31:21, for the GPIO header pins 10..0.'},
 {id:'hex_seg',w:48,st:'MEM',d:'M1475,710 V886 H1650',lab:[[1560,882,'hex_seg']],from:'hexd.seg',to:['board.HEX0..5'],act:s=>devAccess(s,1)&&s.M.k==='store',
  desc:'Six raw 7-segment bytes from the hex device. fpga_top inverts them onto HEX0..HEX5 (active low).'},
 {id:'uart_tx',k:'c',w:1,st:'MEM',d:'M1490,710 V898 H1650',lab:[[1560,894,'uart_tx']],from:'uart.tx',to:['board.GPIO(34)'],act:s=>!!s.io.u.busy,
  desc:'UART transmit line (idle 1), on GPIO pin 34.'},
 {id:'uart_rx',k:'c',w:1,st:'MEM',d:'M1650,910 H1515 V710',lab:[[1560,906,'uart_rx']],from:'board.GPIO(35)',to:['uart.rx'],act:s=>s.v.uart_rx===0||!!s.io.u.rstate,
  desc:'UART receive line from GPIO pin 35. The uart double-synchronises it itself.'},
 // ---- hazard outputs ----
 {id:'stall_f',k:'c',w:1,st:'ID',d:'M400,945 V880 H127 V510 M185,405 V394',lab:[[260,876,'stall_f'],[185,390,'stall_f','middle']],from:'hz.stall_f',to:['pcreg.en (inv)','imux.sel'],act:s=>s.v.stall_f,desc:'Hold the PC for one cycle on a load-use hazard; imem_addr then re-reads the same instruction.'},
 {id:'stall_d',k:'c',w:1,st:'ID',d:'M420,945 V870 H356 V790',lab:[[352,822,'stall_d','end']],from:'hz.stall_d',to:['ifid.en (inv)'],act:s=>s.v.stall_d,desc:'Hold IF/ID for one cycle on a load-use hazard.'},
 {id:'flush_d',k:'c',w:1,st:'ID',d:'M440,945 V860 H364 V790',lab:[[352,836,'flush_d','end']],from:'hz.flush_d',to:['ifid.clr'],act:s=>s.v.flush_d,desc:'Clear IF/ID instr and valid on a redirect.'},
];
NETS.forEach(n => { n.name = n.name || n.id; });
const NAMES = [...new Set(NETS.map(n => n.name))];
const netByName = name => NETS.filter(n => n.name === name);
const mainNet = name => NETS.find(n => n.name === name && n.desc) || netByName(name)[0];
const blkOf = ep => ep.split('.')[0];
const BLK = Object.fromEntries(BLOCKS.map(b => [b.id, b]));
const blockFiles = b => b.file.split(',').map(s => s.trim());

/* ===================== DRAW ===================== */
const svg = $('#svg');
function txt(x, y, t, anchor = 'start', cls = '', rot) {
  return `<text x="${x}" y="${y}" text-anchor="${anchor}" class="${cls}"${rot ? ` transform="rotate(-90 ${x} ${y})"` : ''}>${esc(t)}</text>`;
}
function shapeOf(b, r) {
  if (r) return `<rect class="shape" x="${r[0]}" y="${r[1]}" width="${r[2]}" height="${r[3]}"/>`;
  if (b.rect) return `<rect class="shape" x="${b.rect[0]}" y="${b.rect[1]}" width="${b.rect[2]}" height="${b.rect[3]}"/>`;
  return `<polygon class="shape" points="${b.poly.map(p => p.join(',')).join(' ')}"/>`;
}
function badgePos(b) {
  if (b.rect) return [b.rect[0] + b.rect[2] - 1, b.rect[1] + 1];
  const xs = b.poly.map(p => p[0]), ys = b.poly.map(p => p[1]);
  return [Math.max(...xs) - 1, Math.min(...ys) + 1];
}
function draw() {
  let h = `<defs><marker id="ar" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto"><path d="M0,0 L8,4 L0,8 z" style="fill:var(--ctl)"/></marker></defs>`;
  h += `<rect x="0" y="0" width="1900" height="1040" fill="transparent" class="bg"/>`;
  h += [['IF',190],['ID',560],['EX',1005],['MEM',1420],['WB',1750]].map(([t, x]) => txt(x, 24, t, 'middle', 'st')).join('');
  const clk = b => b.clk ? `<polyline class="clk" points="${b.clk[0] - 7},${b.clk[1]} ${b.clk[0]},${b.clk[1] - 8} ${b.clk[0] + 7},${b.clk[1]}"/>` : '';
  const blockSvg = b => `<g class="blk ${b.cls}" data-blk="${b.id}">${shapeOf(b)}${b.rect2 ? shapeOf(b, b.rect2) : ''}${clk(b)}${b.id === 'pcreg' ? '<polyline points="118,450 127.5,460 137,450" fill="none" style="stroke:var(--wire)" stroke-width="1.4"/>' : ''}${b.id === 'rf' ? '<polyline points="456,310 466,320 476,310" fill="none" style="stroke:var(--wire)" stroke-width="1.4"/>' : ''}</g>`;
  h += BLOCKS.filter(b => b.cls === 'pipe').map(blockSvg).join('');
  for (const n of NETS) {
    const dots = (n.dots || []).map(([x, y]) => `<circle class="dot" cx="${x}" cy="${y}" r="3"/>`).join('');
    h += `<g class="net ${n.k === 'c' ? 'c' : ''}" data-net="${n.name}" data-id="${n.id}"><path class="v" d="${n.d}"${n.id === 'pc_src' ? ' marker-end="url(#ar)"' : ''}/>${dots}<path class="hit" d="${n.d}"/></g>`;
  }
  h += BLOCKS.filter(b => b.cls !== 'pipe').map(blockSvg).join('');
  h += `<line x1="190" y1="675" x2="200" y2="675" style="stroke:var(--wire)" stroke-width="1.6"/>`;
  for (const b of BLOCKS) for (const [x, y, t, a, c] of (b.t || [])) h += txt(x, y, t, a, c);
  for (const n of NETS) for (const [x, y, t, a = 'start', c = '', rot] of n.lab) {
    h += `<text x="${x}" y="${y}" text-anchor="${a}" class="nl ${n.k === 'c' ? 'c' : ''} ${c}" data-net="${n.name}" data-base="${esc(t)}"${rot ? ` transform="rotate(-90 ${x} ${y})"` : ''}>${esc(t)}</text>`;
  }
  const hzl = {rs1_d:500,rs2_d:550,flush_e:720,forward_a_e:800,forward_b_e:880,rs1_e:960,rs2_e:1010,rd_e:1060,load_e:1110,pc_src:1165,rd_m:1320,reg_write_m:1400,rd_w:1620,reg_write_w:1690,stall_f:400,stall_d:420,flush_d:440};
  const hzShort = {forward_a_e:'fwd_a', forward_b_e:'fwd_b', reg_write_m:'rw_m', reg_write_w:'rw_w', stall_f:'sf', stall_d:'sd', flush_d:'fd'};
  for (const [nm, x] of Object.entries(hzl)) {
    const c = mainNet(nm).k === 'c' ? 'c' : '';
    h += `<text x="${x}" y="962" text-anchor="middle" class="nl ${c}" style="font-size:9px" data-net="${nm}" data-base="${hzShort[nm] || nm}">${hzShort[nm] || nm}</text>`;
  }
  // status badges, coloured by rtl.js once the status is known
  for (const b of BLOCKS) { if (b.cls === 'pipe') continue; const [x, y] = badgePos(b); h += `<circle class="sbadge" data-sb="${b.id}" cx="${x}" cy="${y}" r="${b.id === 'gpio' || b.id === 'hexd' || b.id === 'uart' || b.id === 'timer' || b.id === 'irqc' ? 3.5 : 5}"/>`; }
  svg.innerHTML = h;
}
draw();
