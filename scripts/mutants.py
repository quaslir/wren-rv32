L = "8 * k + 7 downto 8 * k"


def tb(name, tbname, stop="200ms", **g):
    return {"name": name, "tb": tbname, "generics": g, "stop": stop}


GPIO = [
    ("G01", "ODR/DIR write ignores be (uses be(0) for all lanes)",
     [("if be(k) = '1' then", "if be(0) = '1' then")]),
    ("G02", "PR: write-1-to-clear wins over a new event",
     [("(pr(%s) and not wd(%s)) or ev(%s)" % (L, L, L), "(pr(%s) or ev(%s)) and not wd(%s)" % (L, L, L))]),
    ("G03", "PR set only when IMR=1",
     [("pr(%s) <= pr(%s) or ev(%s);" % (L, L, L), "pr(%s) <= pr(%s) or (ev(%s) and imr(%s));" % (L, L, L, L))]),
    ("G04", "PR clear ignores be",
     [("be(k) = '1' and reg = \"001001\"", "reg = \"001001\"")]),
    ("G05", "PR clear ignores sel",
     [("(sel = '1' and we = '1' and be(k) = '1' and reg", "(we = '1' and be(k) = '1' and reg")]),
    ("G06", "PR written directly instead of write-1-to-clear",
     [("(pr(%s) and not wd(%s)) or ev(%s)" % (L, L, L), "wd(%s) or ev(%s)" % (L, L))]),
    ("G07", "SET behaves like ODR write",
     [("wd(%s) or odr(%s);" % (L, L), "wd(%s);" % L)]),
    ("G08", "CLR toggles instead of clearing",
     [("odr(%s) and not wd(%s);" % (L, L), "odr(%s) xor wd(%s);" % (L, L))]),
    ("G09", "RTSR and FTSR swapped in edge detector",
     [("(gpio_in and not prev and rtsr) or (not gpio_in and prev and ftsr)",
       "(gpio_in and not prev and ftsr) or (not gpio_in and prev and rtsr)")]),
    ("G10", "rising trigger is level-sensitive",
     [("(gpio_in and not prev and rtsr)", "(gpio_in and rtsr)")]),
    ("G11", "irq registered instead of combinational",
     [("    signal ev   : std_logic_vector(31 downto 0) := (others => '0');",
       "    signal ev   : std_logic_vector(31 downto 0) := (others => '0');\n    signal irq_r : std_logic := '0';"),
      ("            prev <= gpio_in;\n",
       "            prev <= gpio_in;\n            if (pr and imr) /= x\"00000000\" then irq_r <= '1'; else irq_r <= '0'; end if;\n"),
      ("    irq      <= '1' when (pr and imr) /= x\"00000000\" else '0';", "    irq      <= irq_r;")]),
    ("G12", "PR not cleared by reset",
     [("                pr   <= (others => '0');\n", "")]),
    ("G13", "IMR not cleared by reset",
     [("                imr  <= (others => '0');\n", "")]),
    ("G14", "IMR read returns RTSR",
     [("imr when reg = \"000110\"", "rtsr when reg = \"000110\"")]),
    ("G15", "irq = |(PR or IMR)",
     [("(pr and imr) /= x\"00000000\"", "(pr or imr) /= x\"00000000\"")]),
    ("G16", "prev never updated",
     [("            prev <= gpio_in;\n", "")]),
    ("G17", "FTSR write decoded at reg 10 (off by two)",
     [("when \"001000\" =>\n                                    ftsr", "when \"001010\" =>\n                                    ftsr")]),
    ("G18", "ODR lane k written from wd(7:0)",
     [("odr(%s) <= wd(%s);\n                                when \"000010\"" % (L, L),
       "odr(%s) <= wd(7 downto 0);\n                                when \"000010\"" % L)]),
    ("G19", "register writes ignore we",
     [("if sel = '1' and we = '1' then", "if sel = '1' then")]),
    ("G20", "IDR read returns registered input",
     [("rd <= gpio_in when reg", "rd <= prev when reg")]),
    ("G21", "unused reg 3 aliases DIR on read",
     [("dir when reg = \"000010\" else", "dir when reg(5 downto 1) = \"00001\" else")]),
    ("G22", "SET/CLR read back ODR",
     [("pr when reg = \"001001\" else", "pr when reg = \"001001\" else\n          odr when reg = \"000100\" or reg = \"000101\" else")]),
    ("G23", "event on another bit lost while PR lane is written",
     [("(pr(%s) and not wd(%s)) or ev(%s)" % (L, L, L), "(pr(%s) and not wd(%s)) or (ev(%s) and wd(%s))" % (L, L, L, L))]),
    ("G24", "irq only looks at bits 15:0",
     [("(pr and imr) /= x\"00000000\"", "(pr(15 downto 0) and imr(15 downto 0)) /= x\"0000\"")]),
    ("G25", "PR clear lane k uses be(k+1)",
     [("be(k) = '1' and reg = \"001001\"", "be((k + 1) mod 4) = '1' and reg = \"001001\"")]),
    ("G26", "write decoder ignores reg(5)",
     [("                            case reg is", "                            case '0' & reg(4 downto 0) is")]),
    ("G27", "SET affects lane 0 only",
     [("wd(%s) or odr(%s);" % (L, L), "wd(%s) or odr(%s);\n                                    if k /= 0 then odr(%s) <= odr(%s); end if;" % (L, L, L, L))]),
    ("G28", "W1C clears only when the bit is pending and IMR=1",
     [("(pr(%s) and not wd(%s)) or ev(%s)" % (L, L, L), "(pr(%s) and not (wd(%s) and imr(%s))) or ev(%s)" % (L, L, L, L))]),
    ("G29", "rise and fall combined with xor (equivalent candidate)",
     [("(gpio_in and not prev and rtsr) or (not gpio_in", "(gpio_in and not prev and rtsr) xor (not gpio_in")]),
    ("G30", "prev not reset (equivalent candidate)",
     [("                prev <= (others => '0');\n", "")]),
]

BLOCKS = {
    "gpio": {
        "file": "rtl/soc/gpio.vhd",
        "tests": [tb("tb_gpio", "tb_gpio", N_RANDOM=8000, MIN_COV=1)],
        "mutants": GPIO,
    },
}

IRQC = [
    ("I01", "ENABLE/SOFT write ignores be(0)",
     [("elsif sel = '1' and we = '1' and be(0) = '1' then", "elsif sel = '1' and we = '1' then")]),
    ("I02", "ENABLE/SOFT write uses be(3)",
     [("elsif sel = '1' and we = '1' and be(0) = '1' then", "elsif sel = '1' and we = '1' and be(3) = '1' then")]),
    ("I03", "write ignores sel",
     [("elsif sel = '1' and we = '1' and be(0) = '1' then", "elsif we = '1' and be(0) = '1' then")]),
    ("I04", "write ignores we",
     [("elsif sel = '1' and we = '1' and be(0) = '1' then", "elsif sel = '1' and be(0) = '1' then")]),
    ("I05", "ENABLE not reset",
     [("        enable <= (others => '0');\n", "")]),
    ("I06", "SOFT not reset",
     [("        soft <= '0';\n", "")]),
    ("I07", "gpio and rx bits swapped in PENDING",
     [("pending <= soft & rx_irq & gpio_irq;", "pending <= soft & gpio_irq & rx_irq;")]),
    ("I08", "irq ignores ENABLE",
     [("(pending and enable) /= \"000\"", "pending /= \"000\"")]),
    ("I09", "irq registered",
     [("    signal soft: std_logic := '0';", "    signal soft: std_logic := '0';\n    signal irq_r: std_logic := '0';"),
      ("        if rising_edge(clk) then\n       if rst",
       "        if rising_edge(clk) then\n       if (pending and enable) /= \"000\" then irq_r <= '1'; else irq_r <= '0'; end if;\n       if rst"),
      ("    irq <= '1' when (pending and enable) /= \"000\" else '0';", "    irq <= irq_r;")]),
    ("I10", "ENABLE decoded at reg 3",
     [("when \"000001\" => enable", "when \"000011\" => enable")]),
    ("I11", "SOFT written from wd(1)",
     [("soft <= wd(0);", "soft <= wd(1);")]),
    ("I12", "ENABLE bit 2 not writable",
     [("enable <= wd(2 downto 0);", "enable <= '0' & wd(1 downto 0);")]),
    ("I13", "ENABLE read returns PENDING",
     [("(31 downto 3 => '0') & enable when", "(31 downto 3 => '0') & pending when")]),
    ("I14", "undefined regs read ENABLE",
     [("        (others => '0');\n    irq", "        (31 downto 3 => '0') & enable;\n    irq")]),
    ("I15", "SOFT read decoded at reg 3",
     [("& soft when reg = \"000010\"", "& soft when reg = \"000011\"")]),
    ("I16", "irq needs all enabled sources pending",
     [("(pending and enable) /= \"000\"", "(pending and enable) = enable and enable /= \"000\"")]),
    ("I17", "PENDING read decoder ignores reg(5)",
     [("& pending when reg = \"000000\"", "& pending when reg(4 downto 0) = \"00000\"")]),
    ("I18", "write to PENDING (reg 0) sets SOFT",
     [("            when others => null;\n        end case;", "            when \"000000\" => soft <= wd(0);\n            when others => null;\n        end case;")]),
]

BLOCKS["irqc"] = {
    "file": "rtl/soc/irqc.vhd",
    "tests": [tb("tb_irqc", "tb_irqc", N_RANDOM=6000, MIN_COV=1)],
    "mutants": IRQC,
}

MMIO = [
    ("M01", "window ignores addr(30)", [("unsigned(addr(30 downto 12)) = 0", "unsigned(addr(29 downto 12)) = 0")]),
    ("M02", "window ignores addr(12): 0x8000_1xxx aliases", [("unsigned(addr(30 downto 12)) = 0", "unsigned(addr(30 downto 13)) = 0")]),
    ("M03", "GPIO select ignores window", [("sel_gpio <= '1' when in_range = '1' and addr(11 downto 8) = \"0000\"",
                                           "sel_gpio <= '1' when addr(11 downto 8) = \"0000\"")]),
    ("M04", "irqc at device 5", [("addr(11 downto 8) = \"0100\"", "addr(11 downto 8) = \"0101\"")]),
    ("M05", "timer select decodes only addr(9:8)", [("in_range = '1' and addr(11 downto 8) = \"0011\"", "in_range = '1' and addr(9 downto 8) = \"11\"")]),
    ("M06", "UART re tied high", [("                re     => re,", "                re     => '1',")]),
    ("M07", "UART rx_irq not connected to irqc", [("rx_irq => uart_rx_irq,", "rx_irq => '0',")]),
    ("M08", "gpio_irq and rx_irq swapped", [("gpio_irq => gpio_irq,", "gpio_irq => uart_rx_irq,"), ("rx_irq => uart_rx_irq,", "rx_irq => gpio_irq,")]),
    ("M09", "irqc read returns timer", [("irq_rd when sel_irq = '1'", "timer_rd when sel_irq = '1'")]),
    ("M10", "out-of-window read returns GPIO", [("uart_rd when sel_uart = '1' else\n          (others => '0');", "uart_rd when sel_uart = '1' else\n          gpio_rd;")]),
    ("M11", "GPIO reg field shifted by one", [("                reg      => addr(7 downto 2),", "                reg      => addr(8 downto 3),")]),
    ("M12", "irqc sel = window only", [("            sel => sel_irq,", "            sel => in_range,")]),
    ("M13", "UART sel = window only", [("                sel    => sel_uart,", "                sel    => in_range,")]),
    ("M14", "timer be forced 1111", [("            be   => be,", "            be   => \"1111\",")]),
    ("M15", "gpio_out and gpio_oe swapped", [("                gpio_out => gpio_out,\n                gpio_oe  => gpio_oe,", "                gpio_out => gpio_oe,\n                gpio_oe  => gpio_out,")]),
    ("M16", "UART at device 6", [("addr(11 downto 8) = \"0010\"", "addr(11 downto 8) = \"0110\"")]),
    ("M17", "UART re gated by we", [("                re     => re,", "                re     => re and not we,")]),
    ("M18", "GPIO write strobe = re", [("                we       => we,", "                we       => re,")]),
    ("M19", "read mux: timer before GPIO", [("rd <= gpio_rd when sel_gpio = '1' else", "rd <= timer_rd when sel_timer = '1' else gpio_rd when sel_gpio = '1' else")]),
    ("M20", "window checks bits 31:12", [("unsigned(addr(30 downto 12)) = 0", "unsigned(addr(31 downto 12)) = 16#80000#")]),
]

BLOCKS["mmio"] = {
    "file": "rtl/soc/mmio.vhd",
    "tests": [tb("tb_mmio", "tb_mmio", stop="400ms", N_RANDOM=15000, MIN_COV=1)],
    "mutants": MMIO,
}

import subprocess as _sp
from pathlib import Path as _P

_R = _P(__file__).resolve().parent.parent


def _host(name):
    exe = _R / name
    if not exe.exists():
        return 0
    return int(_sp.run([str(exe)], capture_output=True, text=True).stdout.strip())


_ECHO = "'Hello, wren-rv32! RX irq echo 0123456789 ~{|}'"


def _sys(tag, check_bus=True):
    b = str(_R / "build" / "sys")
    common = {"MEM_DEPTH": 8192, "SEED": 1, "CHECK_BUS": str(check_bus).lower()}
    cfg = {
        "memmap": dict(PROG=b + "/memmap.hex", EXPECTED=0, RX_TEXT="Z",
                       WAIT_LED3="true", MIN_ROM_ST=5, MIN_ROM_LD=248, MIN_ROM_FETCH=3, MIN_IO_ST_OOW=4, MIN_RAM_ST_IO_ALIAS=8),
        "rx_victim": dict(PROG=b + "/rx_victim.hex", RESULT_ISR_RX="true", N_RX=60, RX_GAP_MAX=40, WAIT_LED3="false",
                          MIN_RX_VICTIM=1, MIN_RX_MAIN=1, MIN_RX_ISR=1),
        "rx_echo": dict(PROG=b + "/rx_echo.hex", EXPECTED=_host("build/sys/rx_echo_host"), RX_TEXT=_ECHO, EXPECT_TX=_ECHO,
                        WAIT_LED3="false", MIN_RX_ISR=45),
        "irq_prio": dict(PROG=b + "/irq_prio.hex", EXPECTED=_host("build/sys/irq_prio_host"), WAIT_LED3="true",
                         RAND_PRESS="true", MIN_BOTH=8, MIN_MTI=20, MIN_PRESS=20),
    }[tag]
    cfg.update(common)
    t = tb("sys_" + tag + ("" if check_bus else "_func"), "tb_cpu_sys", stop="100ms", **cfg)
    g = " ".join("-g%s=%s" % kv for kv in cfg.items())
    t["cmd"] = ("mkdir -p wsys && nice -n 19 ghdl -i --std=08 --workdir=wsys $(ls rtl/*/*.vhd | grep -v '/boot_rom_pkg[.]vhd$') "
                "%s/boot_rom_pkg.vhd tb/cpu/tb_cpu_sys.vhd && nice -n 19 ghdl -m --std=08 --workdir=wsys tb_cpu_sys >/dev/null && "
                "nice -n 19 ghdl -r --std=08 --workdir=wsys tb_cpu_sys %s --ieee-asserts=disable --assert-level=warning "
                "--stop-time=100ms" % (b, g))
    return t


CPU = [
    ("C01", "ram_we ignores is_ram", [("ram_we    <= mem_write and is_ram;", "ram_we    <= mem_write;")]),
    ("C02", "ram_we = mem_write and not is_io (ROM stores reach RAM)", [("ram_we    <= mem_write and is_ram;", "ram_we    <= mem_write and not is_io;")]),
    ("C03", "io_we ignores is_io", [("io_we     <= mem_write and is_io;", "io_we     <= mem_write;")]),
    ("C04", "io_re ignores mem_read", [("io_re     <= mem_read and is_io;", "io_re     <= is_io;")]),
    ("C05", "io_re ignores is_io", [("io_re     <= mem_read and is_io;", "io_re     <= mem_read;")]),
    ("C06", "is_rom ignores bit 31 (equivalent candidate)", [("alu_result(31) = '0' and alu_result(30) = '1'", "alu_result(30) = '1'")]),
    ("C07", "read mux uses undelayed is_io", [("read_data <= io_rd_w when is_io_w = '1'", "read_data <= io_rd_w when is_io = '1'")]),
    ("C08", "read mux uses undelayed is_rom", [("rom_rd when is_rom_w = '1'", "rom_rd when is_rom = '1'")]),
    ("C09", "I/O read data not registered", [("read_data <= io_rd_w when", "read_data <= io_rd when")]),
    ("C10", "fetch ROM select from bit 29", [("is_rom_f <= imem_addr(30);", "is_rom_f <= imem_addr(29);")]),
    ("C11", "ROM data port gets the full address", [("addr   => \"00\" & alu_result(29 downto 0),", "addr   => alu_result,")]),
    ("C12", "core irq tied low", [("            irq        => irq,", "            irq        => '0',")]),
    ("C13", "core mtip tied low", [("            mtip       => mtip,", "            mtip       => '0',")]),
    ("C14", "uart_rx not connected", [("uart_rx => uart_rx,", "uart_rx => '1',")]),
    ("C15", "gpio_in shifted by one", [("gpio_in   => gpio_in,", "gpio_in   => gpio_in(30 downto 0) & '1',")]),
    ("C16", "RAM byte enables forced to 1111", [("wd     => write_data,\n            be     => be,", "wd     => write_data,\n            be     => \"1111\",")]),
    ("C17", "is_io also for bit 30", [("is_io  <= alu_result(31);", "is_io  <= alu_result(31) or alu_result(30);")]),
    ("C18", "fetch ROM select also checks bit 31 (equivalent candidate)", [("is_rom_f <= imem_addr(30);", "is_rom_f <= imem_addr(30) and not imem_addr(31);")]),
    ("C19", "read mux: ROM before I/O (equivalent candidate)",
     [("read_data <= io_rd_w when is_io_w = '1' else \n        rom_rd when is_rom_w = '1' else",
       "read_data <= rom_rd when is_rom_w = '1' else \n        io_rd_w when is_io_w = '1' else")]),
    ("C20", "io_re delayed by one cycle",
     [("            is_rom_w <= is_rom;", "            is_rom_w <= is_rom;\n            io_re_d <= mem_read and is_io;"),
      ("    signal is_ram     : std_logic                     := '0';", "    signal is_ram     : std_logic                     := '0';\n    signal io_re_d    : std_logic                     := '0';"),
      ("io_re     <= mem_read and is_io;", "io_re     <= io_re_d;")]),
]

CPU_FAST = ["C01", "C02", "C03", "C04", "C05", "C07", "C08", "C10", "C11", "C16", "C17", "C20"]

BLOCKS["cpu"] = {
    "file": "rtl/soc/cpu.vhd",
    "tests": [_sys("memmap"), _sys("rx_victim")],
    "mutants": [m for m in CPU if m[0] in CPU_FAST],
}
BLOCKS["cpu_func"] = {
    "file": "rtl/soc/cpu.vhd",
    "tests": [_sys("memmap", False), _sys("rx_victim", False)],
    "mutants": [m for m in CPU if m[0] in CPU_FAST],
}

_CORE_TESTS = [tb("tb_core", "tb_core")]

HAZARD = [
    ("H01", "forward A: WB has priority over MEM",
     [("forward_a_e <= \"10\" when reg_write_m = '1' and rd_m = rs1_e  and rs1_e /= \"00000\" else \n        \"01\" when reg_write_w = '1' and rd_w = rs1_e and rs1_e /= \"00000\" else",
       "forward_a_e <= \"01\" when reg_write_w = '1' and rd_w = rs1_e and rs1_e /= \"00000\" else \n        \"10\" when reg_write_m = '1' and rd_m = rs1_e  and rs1_e /= \"00000\" else")]),
    ("H02", "forward A ignores x0 check", [("rd_m = rs1_e  and rs1_e /= \"00000\"", "rd_m = rs1_e")]),
    ("H03", "forward B ignores reg_write_m", [("forward_b_e <= \"10\" when reg_write_m = '1' and rd_m = rs2_e", "forward_b_e <= \"10\" when rd_m = rs2_e")]),
    ("H04", "forward B MEM compares rs1_e", [("\"10\" when reg_write_m = '1' and rd_m = rs2_e and rs2_e", "\"10\" when reg_write_m = '1' and rd_m = rs1_e and rs2_e")]),
    ("H05", "load-use ignores rs2_d", [("(rd_e = rs1_d or rd_e = rs2_d)", "(rd_e = rs1_d)")]),
    ("H06", "load-use stalls for rd_e = x0 too (equivalent candidate)", [("rd_e = rs2_d) and rd_e /= \"00000\"", "rd_e = rs2_d)")]),
    ("H07", "load-use stall not suppressed by a redirect", [("        and br_flush = '0' else '0';", "        else '0';")]),
    ("H08", "flush_e without load-use bubble", [("flush_e <= br_flush or lw_stall;", "flush_e <= br_flush;")]),
    ("H09", "stall_d never asserted", [("stall_d <= lw_stall;", "stall_d <= '0';")]),
    ("H10", "flush_d never asserted", [("flush_d <= br_flush;", "flush_d <= '0';")]),
    ("H11", "forward A from MEM encoded as WB", [("forward_a_e <= \"10\" when", "forward_a_e <= \"01\" when")]),
    ("H12", "redirect only on pc_src=01", [("br_flush <= '0' when pc_src_e = \"00\" else '1';", "br_flush <= '1' when pc_src_e = \"01\" else '0';")]),
    ("H13", "forward B from WB ignores reg_write_w", [("\"01\" when reg_write_w = '1' and rd_w = rs2_e", "\"01\" when rd_w = rs2_e")]),
    ("H14", "stall_f never asserted", [("stall_f <= lw_stall;", "stall_f <= '0';")]),
]

CONTROLLER = [
    ("K01", "mem_write_m not cancelled by an interrupt", [("mem_write_m  <= mem_write_e and not mis and not take_irq;", "mem_write_m  <= mem_write_e and not mis;")]),
    ("K02", "reg_write_m not cancelled on misalign", [("reg_write_m_raw  <= reg_write_e and not mis and not take_irq;", "reg_write_m_raw  <= reg_write_e and not take_irq;")]),
    ("K03", "mem_read_m not cancelled by an interrupt (RXDATA victim consumed)", [("if result_src_e = \"001\" and mis = '0' and take_irq = '0' then", "if result_src_e = \"001\" and mis = '0' then")]),
    ("K04", "mret wins over an interrupt", [("mret       <= mret_e and not take_irq;", "mret       <= mret_e;")]),
    ("K05", "branch condition ignores funct3(0)", [("(funct3_e_raw(2) xor zero xor funct3_e_raw(0))", "(funct3_e_raw(2) xor zero)")]),
    ("K06", "CSR write not cancelled by an interrupt", [("csr_we     <= csr_we_e and not take_irq;", "csr_we     <= csr_we_e;")]),
    ("K07", "illegal not gated by valid_e", [("illegal    <= illegal_e and valid_e_raw and not take_irq;", "illegal    <= illegal_e and not take_irq;")]),
    ("K08", "flush does not clear valid_e", [("                valid_e_raw      <= '0';\n", "")]),
    ("K09", "halfword misalign not detected", [("'1' when mem_access_e = '1' and size = \"01\" and addr_lo(0) = '1' else", "")]),
    ("K10", "load_e decoded from result_src 010", [("load_e     <= '1' when result_src_e = \"001\" else '0';", "load_e     <= '1' when result_src_e = \"010\" else '0';")]),
    ("K11", "ecall not cancelled by an interrupt", [("ecall_i <= ecall_e and valid_e_raw and not take_irq;", "ecall_i <= ecall_e and valid_e_raw;")]),
    ("K12", "funct3_m taken from the D stage", [("funct3_m     <= funct3_e_raw;", "funct3_m     <= funct3;")]),
    ("K13", "jumps not taken", [("(funct3_e_raw(2) xor zero xor funct3_e_raw(0))) or jump_e;", "(funct3_e_raw(2) xor zero xor funct3_e_raw(0)));")]),
    ("K14", "mret has priority over irq in pc_src",
     [("    pc_src     <= \"10\" when take_irq = '1' or ecall_i = '1' else -- irq -> mtvec\n                  \"11\" when mret_e = '1' else -- mret -> mepc",
       "    pc_src     <= \"11\" when mret_e = '1' else\n                  \"10\" when take_irq = '1' or ecall_i = '1' else")]),
    ("K15", "flush_e does not clear mem_write_e", [("                mem_write_e  <= '0';\n                result_src_e", "                result_src_e")]),
    ("K16", "reg_write_w skips the M stage", [("reg_write_w <= reg_write_m_raw;", "reg_write_w <= reg_write_e;")]),
]

CSR = [
    ("S01", "mepc saves pc+4", [("mepc_reg <= pc(31 downto 2); -- save return address", "mepc_reg <= std_logic_vector(unsigned(pc(31 downto 2)) + 1);")]),
    ("S02", "MTI reported when both are pending (priority swapped)",
     [("if external_ready = '1' then\n                        mcause_reg <= x\"8000000B\";\n                    else\n                        mcause_reg <= x\"80000007\";",
       "if internal_ready = '1' then\n                        mcause_reg <= x\"80000007\";\n                    else\n                        mcause_reg <= x\"8000000B\";")]),
    ("S03", "MPIE not saved on trap", [("mpie_bit <= mie_bit; -- remember old MIE", "mpie_bit <= '0';")]),
    ("S04", "MIE not cleared on trap", [("mie_bit  <= '0';    -- disable interrupts in handler", "null;")]),
    ("S05", "mret does not set MPIE", [("mpie_bit <= '1';    -- MPIE = 1 per spec", "mpie_bit <= mpie_bit;")]),
    ("S06", "MEIE written from bit 3", [("meie_bit <= new_value(11);", "meie_bit <= new_value(3);")]),
    ("S07", "MTIE written from bit 5", [("mtie     <= new_value(7);", "mtie     <= new_value(5);")]),
    ("S08", "csrrs acts like csrrw", [("read_value or src when op = \"10\"", "src when op = \"10\"")]),
    ("S09", "csrrc acts like and", [("read_value and not src when op = \"11\"", "read_value and src when op = \"11\"")]),
    ("S10", "take_irq ignores MIE", [("take_irq_int <= mie_bit and (external_ready or internal_ready);", "take_irq_int <= (external_ready or internal_ready);")]),
    ("S11", "external interrupt ignores MEIE", [("external_ready <= irq and meie_bit;", "external_ready <= irq;")]),
    ("S12", "mip.MEIP reads MEIE", [("read_value(11) <= irq;  -- MEIP", "read_value(11) <= meie_bit;  -- MEIP")]),
    ("S13", "ecall mcause = 8", [("mcause_reg <= x\"0000000B\";", "mcause_reg <= x\"00000008\";")]),
    ("S14", "mepc write drops two bits", [("mepc_reg <= new_value(31 downto 2);", "mepc_reg <= new_value(29 downto 0);")]),
    ("S15", "ecall does not clear MIE", [("                    mcause_reg <= x\"0000000B\";\n                    mie_bit    <= '0';", "                    mcause_reg <= x\"0000000B\";")]),
    ("S16", "mtvec read returns mepc", [("read_value(31 downto 2) <= mtvec_reg;", "read_value(31 downto 2) <= mepc_reg;")]),
]

BLOCKS["hazard"] = {"file": "rtl/core/hazard.vhd", "tests": [tb("tb_hazard_unit", "tb_hazard_unit")] + _CORE_TESTS, "mutants": HAZARD}
BLOCKS["controller"] = {"file": "rtl/core/controller.vhd", "tests": [tb("tb_controller", "tb_controller", N_RANDOM=40000)] + _CORE_TESTS, "mutants": CONTROLLER}
BLOCKS["csr"] = {"file": "rtl/core/csr.vhd", "tests": [tb("tb_csr", "tb_csr", N_RANDOM=15000)] + _CORE_TESTS, "mutants": CSR}
