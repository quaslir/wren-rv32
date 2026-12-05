library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_cpu_sys is
    generic(
        PROG          : string   := "build/sys/memmap.hex";
        MEM_DEPTH     : positive := 8192;
        EXPECTED      : integer  := 0;
        RESULT_ISR_RX : boolean  := false;
        MAX_CYCLES    : positive := 4000000;
        SEED          : positive := 1;
        DIV           : positive := 16;
        RX_TEXT       : string   := "";
        N_RX          : natural  := 0;
        RX_GAP_MIN    : natural  := 0;
        RX_GAP_MAX    : natural  := 120;
        EXPECT_TX     : string   := "";
        WAIT_LED3     : boolean  := true;
        RAND_PRESS    : boolean  := false;
        PRESS_GAP_MIN : positive := 200;
        PRESS_GAP_MAX : positive := 1200;
        MIN_ROM_ST    : natural  := 0;
        MIN_ROM_LD    : natural  := 0;
        MIN_ROM_FETCH : natural  := 0;
        MIN_IO_ST_OOW : natural  := 0;
        MIN_RAM_ST_IO_ALIAS : natural := 0;
        MIN_RX_VICTIM : natural  := 0;
        MIN_RX_MAIN   : natural  := 0;
        MIN_RX_ISR    : natural  := 0;
        MIN_BOTH      : natural  := 0;
        MIN_MTI       : natural  := 0;
        MIN_PRESS     : natural  := 0;
        CHECK_BUS     : boolean  := true;
        MAX_ERR       : positive := 20
    );
end entity tb_cpu_sys;

architecture sim of tb_cpu_sys is
    constant T        : time := 10 ns;
    constant HALT_BEQ : std_logic_vector(31 downto 0) := x"00000063";
    constant KEY      : natural := 20;
    constant DONE_B   : natural := 21;
    constant RXDATA_A : std_logic_vector(31 downto 0) := x"80000208";

    type byte_arr is array (0 to 4095) of std_logic_vector(7 downto 0);

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal gpio_in  : std_logic_vector(31 downto 0) := (KEY => '1', others => '0');
    signal gpio_out : std_logic_vector(31 downto 0);
    signal gpio_oe  : std_logic_vector(31 downto 0);
    signal uart_rx  : std_logic := '1';
    signal uart_tx  : std_logic;
    signal done     : boolean := false;
    signal tx_on    : boolean := false;
    signal tx_buf   : byte_arr := (others => x"00");
    signal tx_n     : natural := 0;
    signal tx_ferr  : natural := 0;
    signal io_rd_q  : std_logic_vector(31 downto 0) := (others => '0');
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.cpu
        generic map(
            INIT_FILE => PROG,
            MEM_DEPTH => MEM_DEPTH
        )
        port map(
            clk      => clk,
            rst      => rst,
            gpio_in  => gpio_in,
            gpio_out => gpio_out,
            gpio_oe  => gpio_oe,
            uart_rx  => uart_rx,
            uart_tx  => uart_tx
        );

    io_rd_q <= <<signal dut.io_rd : std_logic_vector(31 downto 0)>> when rising_edge(clk);

    tx_rx : process
        variable b : std_logic_vector(7 downto 0);
    begin
        wait until tx_on;
        loop
            wait until falling_edge(uart_tx) or done;
            exit when done;
            wait for DIV * T / 2;
            if uart_tx /= '0' then
                next;
            end if;
            for i in 0 to 7 loop
                wait for DIV * T;
                b(i) := uart_tx;
            end loop;
            wait for DIV * T;
            if uart_tx /= '1' then
                tx_ferr <= tx_ferr + 1;
            end if;
            tx_buf(tx_n) <= b;
            tx_n <= tx_n + 1;
        end loop;
        wait;
    end process;

    stim : process
        alias pc          is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr       is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal     is <<signal dut.illegal : std_logic>>;
        alias alu_result  is <<signal dut.alu_result : std_logic_vector(31 downto 0)>>;
        alias mem_write   is <<signal dut.mem_write : std_logic>>;
        alias mem_read    is <<signal dut.mem_read : std_logic>>;
        alias ram_we      is <<signal dut.ram_we : std_logic>>;
        alias io_we       is <<signal dut.io_we : std_logic>>;
        alias io_re       is <<signal dut.io_re : std_logic>>;
        alias read_data   is <<signal dut.read_data : std_logic_vector(31 downto 0)>>;
        alias rom_rd      is <<signal dut.rom_rd : std_logic_vector(31 downto 0)>>;
        alias ram_rd      is <<signal dut.ram_rd : std_logic_vector(31 downto 0)>>;
        alias imem_addr   is <<signal dut.imem_addr : std_logic_vector(31 downto 0)>>;
        alias rom_instr   is <<signal dut.rom_instr : std_logic_vector(31 downto 0)>>;
        alias ram_instr   is <<signal dut.ram_instr : std_logic_vector(31 downto 0)>>;
        alias alu_result_e is <<signal dut.CORE.alu_result_e : std_logic_vector(31 downto 0)>>;
        alias take_irq    is <<signal dut.CORE.datapath_inst.csr_inst.take_irq : std_logic>>;
        alias mie_bit     is <<signal dut.CORE.datapath_inst.csr_inst.mie_bit : std_logic>>;
        alias ext_ready   is <<signal dut.CORE.datapath_inst.csr_inst.external_ready : std_logic>>;
        alias int_ready   is <<signal dut.CORE.datapath_inst.csr_inst.internal_ready : std_logic>>;
        alias csr_mret    is <<signal dut.CORE.datapath_inst.csr_inst.mret : std_logic>>;
        alias mcause_reg  is <<signal dut.CORE.datapath_inst.csr_inst.mcause_reg : std_logic_vector(31 downto 0)>>;
        alias load_e      is <<signal dut.CORE.controller_inst.load_e : std_logic>>;
        alias reg_write   is <<signal dut.CORE.datapath_inst.reg_write : std_logic>>;
        alias rd_w        is <<signal dut.CORE.datapath_inst.rd_w : std_logic_vector(4 downto 0)>>;
        alias result_w    is <<signal dut.CORE.datapath_inst.result_w : std_logic_vector(31 downto 0)>>;
        alias rd_rx       is <<signal dut.mmio_inst.uart_inst.rd_rx : std_logic>>;
        alias rx_valid    is <<signal dut.mmio_inst.uart_inst.rx_valid : std_logic>>;
        alias rxdata      is <<signal dut.mmio_inst.uart_inst.rxdata : std_logic_vector(7 downto 0)>>;
        alias u_ovr       is <<signal dut.mmio_inst.uart_inst.ovr : std_logic>>;
        alias u_ferr      is <<signal dut.mmio_inst.uart_inst.ferr : std_logic>>;
        alias pr          is <<signal dut.mmio_inst.gpio_inst.pr : std_logic_vector(31 downto 0)>>;

        variable s1 : positive := SEED;
        variable s2 : positive := SEED * 13 + 5;
        variable r  : real;
        variable errors, cycles : natural := 0;
        variable last    : std_logic_vector(31 downto 0) := (others => '0');
        variable have, halted, started, finished : boolean := false;
        variable halt_pc : unsigned(31 downto 0) := (others => '0');
        variable prev_pc : std_logic_vector(31 downto 0) := (others => '1');
        variable n_halt  : natural := 0;

        variable p_io, p_rom, p_fetch_rom : boolean := false;
        variable n_ram_st, n_rom_st, n_io_st, n_io_st_oow, n_ram_st_alias : natural := 0;
        variable n_ram_ld, n_rom_ld, n_io_ld, n_rom_fetch : natural := 0;

        variable rx_q : byte_arr;
        variable rx_qh, rx_qt : natural := 0;
        variable rx_total : natural := 0;
        variable snd_active : boolean := false;
        variable snd_bits : std_logic_vector(9 downto 0);
        variable snd_idx, snd_cnt, snd_gap : natural := 0;
        variable snd_sent : natural := 0;
        variable idle_cnt : natural := 0;
        variable cons_pending : boolean := false;
        variable in_trap : boolean := false;
        variable cons_byte : std_logic_vector(7 downto 0);
        variable n_cons_main, n_cons_isr, n_victim : natural := 0;

        variable chk_cause : boolean := false;
        variable n_both, n_mei, n_mti : natural := 0;

        variable presses, clears : natural := 0;
        variable key_hold, key_gap : natural := 0;
        variable pr_prev : std_logic := '0';

        impure function rnd(lo, hi : natural) return natural is
        begin
            uniform(s1, s2, r);
            return lo + integer(floor(r * real(hi - lo + 1))) mod (hi - lo + 1);
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= MAX_ERR then
                report "ERROR cycle " & integer'image(cycles) & " pc=0x" & to_hstring(pc) & " addr=0x" & to_hstring(alu_result)
                    & " mem_write=" & std_logic'image(mem_write) & " mem_read=" & std_logic'image(mem_read)
                    & ": " & msg severity warning;
            end if;
        end procedure;

        procedure bus_monitor is
            variable io, rom, ram : boolean;
            variable e : std_logic;
        begin
            io := alu_result(31) = '1';
            rom := alu_result(31) = '0' and alu_result(30) = '1';
            ram := not io and not rom;
            if mem_write = '1' then
                if ram then
                    n_ram_st := n_ram_st + 1;
                    if unsigned(alu_result(31 downto 12)) = 0 and (alu_result(11 downto 8) = x"0" or alu_result(11 downto 8) = x"2"
                        or alu_result(11 downto 8) = x"3" or alu_result(11 downto 8) = x"4") then
                        n_ram_st_alias := n_ram_st_alias + 1;
                    end if;
                elsif rom then
                    n_rom_st := n_rom_st + 1;
                else
                    n_io_st := n_io_st + 1;
                    if unsigned(alu_result(30 downto 12)) /= 0 then n_io_st_oow := n_io_st_oow + 1; end if;
                end if;
            end if;
            if mem_read = '1' then
                if ram then n_ram_ld := n_ram_ld + 1; elsif rom then n_rom_ld := n_rom_ld + 1; else n_io_ld := n_io_ld + 1; end if;
            end if;
            if p_fetch_rom then n_rom_fetch := n_rom_fetch + 1; end if;
            if not CHECK_BUS then
                p_fetch_rom := imem_addr(30) = '1';
                return;
            end if;
            if mem_write = '1' and ram then e := '1'; else e := '0'; end if;
            if ram_we /= e then fail("ram_we=" & std_logic'image(ram_we) & " expected " & std_logic'image(e)); end if;
            if mem_write = '1' and io then e := '1'; else e := '0'; end if;
            if io_we /= e then fail("io_we=" & std_logic'image(io_we) & " expected " & std_logic'image(e)); end if;
            if mem_read = '1' and io then e := '1'; else e := '0'; end if;
            if io_re /= e then fail("io_re=" & std_logic'image(io_re) & " expected " & std_logic'image(e)); end if;
            if p_io then
                if read_data /= io_rd_q then fail("read_data=0x" & to_hstring(read_data) & " expected registered I/O data 0x" & to_hstring(io_rd_q)); end if;
            elsif p_rom then
                if read_data /= rom_rd then fail("read_data=0x" & to_hstring(read_data) & " expected ROM data 0x" & to_hstring(rom_rd)); end if;
            else
                if read_data /= ram_rd then fail("read_data=0x" & to_hstring(read_data) & " expected RAM data 0x" & to_hstring(ram_rd)); end if;
            end if;
            if p_fetch_rom then
                if instr /= rom_instr then fail("instr=0x" & to_hstring(instr) & " expected ROM instr 0x" & to_hstring(rom_instr)); end if;
            else
                if instr /= ram_instr then fail("instr=0x" & to_hstring(instr) & " expected RAM instr 0x" & to_hstring(ram_instr)); end if;
            end if;
            p_io := io;
            p_rom := rom;
            p_fetch_rom := imem_addr(30) = '1';
        end procedure;

        procedure rx_monitor is
        begin
            if cons_pending then
                cons_pending := false;
                if reg_write /= '1' or rd_w = "00000" or result_w(7 downto 0) /= cons_byte then
                    fail("RXDATA byte 0x" & to_hstring(cons_byte) & " consumed but the load did not retire with it (reg_write="
                         & std_logic'image(reg_write) & " x" & integer'image(to_integer(unsigned(rd_w))) & "=0x" & to_hstring(result_w) & ")");
                end if;
            end if;
            if rd_rx = '1' and rx_valid = '1' then
                cons_pending := true;
                cons_byte := rxdata;
                if in_trap then n_cons_isr := n_cons_isr + 1; else n_cons_main := n_cons_main + 1; end if;
                if rx_qh = rx_qt then
                    fail("RXDATA 0x" & to_hstring(rxdata) & " consumed but no byte was sent");
                else
                    if rx_q(rx_qh) /= rxdata then
                        fail("RXDATA consumed 0x" & to_hstring(rxdata) & " expected next sent byte 0x" & to_hstring(rx_q(rx_qh)));
                    end if;
                    rx_qh := rx_qh + 1;
                end if;
            end if;
            if u_ovr = '1' then fail("UART overrun"); end if;
            if u_ferr = '1' then fail("UART frame error"); end if;
            if take_irq = '1' and load_e = '1' and alu_result_e = RXDATA_A then n_victim := n_victim + 1; end if;
        end procedure;

        procedure irq_monitor is
        begin
            if chk_cause then
                chk_cause := false;
                if mcause_reg /= x"8000000B" then
                    fail("MEI and MTI pending together, mcause=0x" & to_hstring(mcause_reg) & " expected 0x8000000B");
                end if;
            end if;
            if take_irq = '1' then
                if ext_ready = '1' then n_mei := n_mei + 1; elsif int_ready = '1' then n_mti := n_mti + 1; end if;
                if ext_ready = '1' and int_ready = '1' then
                    n_both := n_both + 1;
                    chk_cause := true;
                end if;
            end if;
            if take_irq = '1' then in_trap := true; elsif csr_mret = '1' then in_trap := false; end if;
            if pr(KEY) = '0' and pr_prev = '1' then clears := clears + 1; end if;
            pr_prev := pr(KEY);
        end procedure;

        procedure press is
        begin
            gpio_in(KEY) <= '0';
            presses := presses + 1;
            key_hold := rnd(1, 4);
            key_gap := rnd(PRESS_GAP_MIN, PRESS_GAP_MAX);
        end procedure;

        procedure next_frame is
            variable b : std_logic_vector(7 downto 0);
        begin
            if RX_TEXT'length > 0 then
                b := std_logic_vector(to_unsigned(character'pos(RX_TEXT(RX_TEXT'low + snd_sent)), 8));
            else
                b := std_logic_vector(to_unsigned(rnd(0, 255), 8));
            end if;
            snd_bits := '1' & b & '0';
            snd_idx := 0;
            snd_cnt := 0;
            snd_active := true;
            snd_sent := snd_sent + 1;
            rx_q(rx_qt) := b;
            rx_qt := rx_qt + 1;
        end procedure;

        impure function tx_text_ok return boolean is
        begin
            if tx_n /= EXPECT_TX'length then return false; end if;
            for i in 0 to EXPECT_TX'length - 1 loop
                if tx_buf(i) /= std_logic_vector(to_unsigned(character'pos(EXPECT_TX(EXPECT_TX'low + i)), 8)) then
                    return false;
                end if;
            end loop;
            return true;
        end function;

        variable got : integer;
    begin
        if RX_TEXT'length > 0 then rx_total := RX_TEXT'length; else rx_total := N_RX; end if;
        rst <= '1';
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until falling_edge(clk);
        rst <= '0';
        wait for 1 ns;
        while cycles < MAX_CYCLES loop
            if is_x(pc) or is_x(instr) then
                report "undefined pc/instruction: pc=0x" & to_hstring(pc) & " instr=0x" & to_hstring(instr) severity failure;
            end if;
            if illegal = '1' then
                fail("illegal instruction in EX");
            end if;
            if instr = HALT_BEQ and pc /= prev_pc then
                if n_halt > 0 and unsigned(pc) = halt_pc then
                    n_halt := n_halt + 1;
                else
                    halt_pc := unsigned(pc);
                    n_halt := 1;
                end if;
            elsif n_halt > 0 and (unsigned(pc) < halt_pc or unsigned(pc) > halt_pc + 8) then
                n_halt := 0;
            end if;
            prev_pc := pc;
            if reg_write = '1' and rd_w /= "00000" then
                last := result_w;
                have := true;
            end if;
            bus_monitor;
            rx_monitor;
            irq_monitor;

            if not started and gpio_out(1 downto 0) = "10" then
                started := true;
                tx_on <= true;
                snd_gap := rnd(RX_GAP_MIN, RX_GAP_MAX);
            end if;

            if started then
                if snd_active then
                    uart_rx <= snd_bits(snd_idx);
                    snd_cnt := snd_cnt + 1;
                    if snd_cnt = DIV then
                        snd_cnt := 0;
                        if snd_idx = 9 then
                            snd_active := false;
                            snd_gap := rnd(RX_GAP_MIN, RX_GAP_MAX);
                        else
                            snd_idx := snd_idx + 1;
                        end if;
                    end if;
                else
                    uart_rx <= '1';
                    if snd_sent < rx_total then
                        if snd_gap > 0 then
                            snd_gap := snd_gap - 1;
                        else
                            next_frame;
                        end if;
                    end if;
                end if;
            end if;

            if gpio_in(KEY) = '0' then
                if key_hold > 0 then key_hold := key_hold - 1; end if;
                if key_hold = 0 then gpio_in(KEY) <= '1'; end if;
            elsif gpio_out(4) = '1' and pr(KEY) = '0' and clears = presses then
                press;
            elsif RAND_PRESS and started and not finished and gpio_out(1 downto 0) = "10" then
                if key_gap > 0 then
                    key_gap := key_gap - 1;
                elsif mie_bit = '1' and pr(KEY) = '0' and clears = presses then
                    press;
                end if;
            end if;

            if started and not finished and not snd_active and snd_sent = rx_total and gpio_in(KEY) = '1' then
                idle_cnt := idle_cnt + 1;
                if idle_cnt > 30 * DIV and (EXPECT_TX'length = 0 or tx_n >= EXPECT_TX'length)
                   and (not WAIT_LED3 or gpio_out(1 downto 0) = "11") then
                    finished := true;
                    gpio_in(19 downto 10) <= std_logic_vector(to_unsigned(presses mod 1024, 10));
                    gpio_in(DONE_B) <= '1';
                end if;
            else
                idle_cnt := 0;
            end if;

            cycles := cycles + 1;
            if n_halt >= 3 then
                halted := true;
                exit;
            end if;
            wait until falling_edge(clk);
            wait for 1 ns;
        end loop;
        for i in 1 to 6 loop
            wait until falling_edge(clk);
            wait for 1 ns;
            if reg_write = '1' and rd_w /= "00000" then last := result_w; end if;
            rx_monitor;
            irq_monitor;
        end loop;

        if not halted then fail("no halt after " & integer'image(MAX_CYCLES) & " cycles"); end if;
        if not have then fail("no register write before halt"); end if;
        if not finished then fail("stimulus phase never finished (started=" & boolean'image(started) & ")"); end if;
        if rx_qh /= rx_qt then
            fail("RX bytes sent " & integer'image(rx_qt) & " but consumed " & integer'image(rx_qh));
        end if;
        if rx_valid = '1' then fail("a received byte is still unread at the end"); end if;
        if EXPECT_TX'length > 0 and not tx_text_ok then
            fail("TX got " & integer'image(tx_n) & " bytes, expected """ & EXPECT_TX & """");
        end if;
        if tx_ferr /= 0 then fail("TX stop bit errors: " & integer'image(tx_ferr)); end if;
        if clears /= presses then
            fail("KEY1 presses " & integer'image(presses) & " but PR(KEY1) cleared " & integer'image(clears) & " times");
        end if;
        if n_rom_st < MIN_ROM_ST then fail("coverage: ROM stores " & integer'image(n_rom_st)); end if;
        if n_rom_fetch < MIN_ROM_FETCH then fail("coverage: fetches from ROM " & integer'image(n_rom_fetch)); end if;
        if n_rom_ld < MIN_ROM_LD then fail("coverage: ROM loads " & integer'image(n_rom_ld)); end if;
        if n_io_st_oow < MIN_IO_ST_OOW then fail("coverage: I/O stores outside the MMIO window " & integer'image(n_io_st_oow)); end if;
        if n_ram_st_alias < MIN_RAM_ST_IO_ALIAS then fail("coverage: RAM stores aliasing I/O offsets " & integer'image(n_ram_st_alias)); end if;
        if n_victim < MIN_RX_VICTIM then fail("coverage: interrupts with lw RXDATA in EX " & integer'image(n_victim)); end if;
        if n_cons_main < MIN_RX_MAIN then fail("coverage: RX bytes read by main code " & integer'image(n_cons_main)); end if;
        if n_cons_isr < MIN_RX_ISR then fail("coverage: RX bytes read in the handler " & integer'image(n_cons_isr)); end if;
        if n_both < MIN_BOTH then fail("coverage: traps with MEI and MTI both pending " & integer'image(n_both)); end if;
        if n_mti < MIN_MTI then fail("coverage: MTI traps " & integer'image(n_mti)); end if;
        if presses < MIN_PRESS then fail("coverage: KEY1 presses " & integer'image(presses)); end if;

        got := to_integer(signed(last));
        report PROG & " seed " & integer'image(SEED) & ": " & integer'image(cycles) & " cycles, result=" & integer'image(got)
            & " (0x" & to_hstring(last) & "); stores ram/rom/io/io-outside-window/ram-alias-io = " & integer'image(n_ram_st) & "/"
            & integer'image(n_rom_st) & "/" & integer'image(n_io_st) & "/" & integer'image(n_io_st_oow) & "/"
            & integer'image(n_ram_st_alias) & "; loads ram/rom/io = " & integer'image(n_ram_ld) & "/" & integer'image(n_rom_ld)
            & "/" & integer'image(n_io_ld) & "; rom fetches " & integer'image(n_rom_fetch) & "; rx sent " & integer'image(rx_qt) & ", read by main " & integer'image(n_cons_main)
            & ", by handler " & integer'image(n_cons_isr) & ", lw-RXDATA victims " & integer'image(n_victim) & "; tx "
            & integer'image(tx_n) & "; traps MEI " & integer'image(n_mei) & ", MTI " & integer'image(n_mti) & ", both pending "
            & integer'image(n_both) & "; presses " & integer'image(presses);
        if RESULT_ISR_RX then
            if got /= n_cons_isr then
                fail("program counted " & integer'image(got) & " bytes in the handler, monitor saw " & integer'image(n_cons_isr));
            end if;
        elsif got /= EXPECTED then
            fail("result " & integer'image(got) & " /= expected " & integer'image(EXPECTED));
        end if;
        assert errors = 0 report "tb_cpu_sys FAILED (" & integer'image(errors) & " errors)" severity failure;
        report "tb_cpu_sys PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;
