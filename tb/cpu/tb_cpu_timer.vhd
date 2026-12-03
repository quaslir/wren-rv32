library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_cpu_timer is
    generic(
        PROG         : string   := "build/timer/timer.hex";
        EXPECTED     : integer  := 0;
        MEM_DEPTH    : positive := 1024;
        MAX_CYCLES   : positive := 400000;
        PERIOD       : positive := 400;
        TICKS        : positive := 10;
        MAX_LATENCY  : positive := 80;
        HALT_REPEATS : positive := 3;
        DRAIN        : natural  := 6;
        MAX_REPORTS  : positive := 10
    );
end entity tb_cpu_timer;

architecture sim of tb_cpu_timer is
    constant T        : time := 10 ns;
    constant HALT_BEQ : std_logic_vector(31 downto 0) := x"00000063";
    constant HALT_JAL : std_logic_vector(31 downto 0) := x"0000006F";
    constant ONES     : unsigned(63 downto 0) := (others => '1');

    signal clk    : std_logic := '0';
    signal rst    : std_logic := '1';
    signal result : std_logic_vector(31 downto 0);
    signal led    : std_logic_vector(9 downto 0);
    signal hex    : std_logic_vector(23 downto 0);
    signal done   : boolean := false;

    function err_name(i : natural) return string is
    begin
        case i is
            when 0  => return "E_RESET";
            when 1  => return "E_COUNTS";
            when 2  => return "E_STEP";
            when 3  => return "E_MONOTONIC";
            when 4  => return "E_WRITE";
            when 5  => return "E_CARRY";
            when 6  => return "E_CMP_RW";
            when 7  => return "E_CMP_BYTE";
            when 8  => return "E_TIME_BYTE";
            when 9  => return "E_EMPTY";
            when 10 => return "E_LED_SIDE";
            when 11 => return "E_DELAY";
            when 12 => return "E_MIP";
            when 13 => return "E_MASKED";
            when 14 => return "E_TICKS";
            when 15 => return "E_CAUSE";
            when 16 => return "E_LATENCY";
            when 17 => return "E_RATE";
            when 18 => return "E_STOP";
            when others => return "bit" & integer'image(i);
        end case;
    end function;

    function merge(old : unsigned(31 downto 0); wd : std_logic_vector(31 downto 0); be : std_logic_vector(3 downto 0))
        return unsigned is
        variable r : unsigned(31 downto 0) := old;
    begin
        for i in 0 to 3 loop
            if be(i) = '1' then
                r(8 * i + 7 downto 8 * i) := unsigned(wd(8 * i + 7 downto 8 * i));
            end if;
        end loop;
        return r;
    end function;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.cpu
        generic map(
            INIT_FILE => PROG,
            MEM_DEPTH => MEM_DEPTH
        )
        port map(
            clk    => clk,
            rst    => rst,
            btn    => '0',
            result => result,
            led    => led,
            hex    => hex
        );

    stim : process
        alias pc         is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr      is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal    is <<signal dut.illegal : std_logic>>;
        alias io_we      is <<signal dut.io_we : std_logic>>;
        alias bus_addr   is <<signal dut.alu_result : std_logic_vector(31 downto 0)>>;
        alias bus_wd     is <<signal dut.write_data : std_logic_vector(31 downto 0)>>;
        alias bus_be     is <<signal dut.be : std_logic_vector(3 downto 0)>>;
        alias mtime_v    is <<signal dut.mmio_inst.timer_inst.mtime : std_logic_vector(63 downto 0)>>;
        alias mtimecmp_v is <<signal dut.mmio_inst.timer_inst.mtimecmp : std_logic_vector(63 downto 0)>>;
        alias mtip       is <<signal dut.mmio_inst.mtip : std_logic>>;
        alias ext_irq    is <<signal dut.mmio_inst.irq : std_logic>>;
        alias take_irq   is <<signal dut.CORE.datapath_inst.csr_inst.take_irq : std_logic>>;
        alias reg_write  is <<signal dut.CORE.datapath_inst.reg_write : std_logic>>;
        alias rd_w       is <<signal dut.CORE.datapath_inst.rd_w : std_logic_vector(4 downto 0)>>;
        alias result_w   is <<signal dut.CORE.datapath_inst.result_w : std_logic_vector(31 downto 0)>>;
        variable cycles    : natural := 0;
        variable errors    : natural := 0;
        variable reports   : natural := 0;
        variable traps     : natural := 0;
        variable last_trap : natural := 0;
        variable min_gap   : natural := 0;
        variable max_gap   : natural := 0;
        variable gap       : natural;
        variable m_time    : unsigned(63 downto 0);
        variable m_cmp     : unsigned(63 downto 0);
        variable time_wr   : natural := 0;
        variable cmp_wr    : natural := 0;
        variable first     : boolean := true;
        variable last      : std_logic_vector(31 downto 0) := (others => '0');
        variable last_rd   : natural := 0;
        variable have      : boolean := false;
        variable halted    : boolean := false;
        variable halt_pc   : unsigned(31 downto 0) := (others => '0');
        variable prev_pc   : std_logic_vector(31 downto 0) := (others => '1');
        variable n_halt    : natural := 0;
        variable n_spec    : natural := 0;
        variable got       : std_logic_vector(31 downto 0);
        variable names     : line;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if reports < MAX_REPORTS then
                reports := reports + 1;
                report "cycle " & integer'image(cycles) & ": " & msg severity warning;
            end if;
        end procedure;

        procedure sample is
        begin
            if reg_write = '1' and rd_w /= "00000" then
                last := result_w;
                last_rd := to_integer(unsigned(rd_w));
                have := true;
            end if;
        end procedure;

        impure function mtime return unsigned is
        begin
            return unsigned(mtime_v);
        end function;

        impure function mtimecmp return unsigned is
        begin
            return unsigned(mtimecmp_v);
        end function;

        procedure check_timer is
            variable sel : std_logic_vector(2 downto 0);
            variable hit : boolean;
        begin
            if is_x(std_logic_vector(mtime)) or is_x(std_logic_vector(mtimecmp)) or is_x(mtip) then
                fail("mtime/mtimecmp/mtip undefined");
                return;
            end if;
            if first then
                first := false;
                if mtimecmp /= ONES then
                    fail("mtimecmp after reset = 0x" & to_hstring(mtimecmp) & ", expected all ones");
                end if;
                if mtime > 16 then
                    fail("mtime after reset = 0x" & to_hstring(mtime));
                end if;
                m_time := mtime;
                m_cmp := mtimecmp;
            else
                if mtime /= m_time then
                    fail("mtime = 0x" & to_hstring(mtime) & ", model 0x" & to_hstring(m_time));
                    m_time := mtime;
                end if;
                if mtimecmp /= m_cmp then
                    fail("mtimecmp = 0x" & to_hstring(mtimecmp) & ", model 0x" & to_hstring(m_cmp));
                    m_cmp := mtimecmp;
                end if;
            end if;
            if (mtip = '1') /= (m_time >= m_cmp) then
                fail("mtip = " & std_logic'image(mtip) & " but mtime=0x" & to_hstring(m_time) & " mtimecmp=0x"
                    & to_hstring(m_cmp));
            end if;

            if take_irq = '1' then
                traps := traps + 1;
                if m_time < m_cmp then
                    fail("trap #" & integer'image(traps) & " taken while the timer is not pending");
                end if;
                if ext_irq = '1' then
                    fail("trap #" & integer'image(traps) & " while the external irq is pending");
                end if;
                if traps > TICKS then
                    fail("trap #" & integer'image(traps) & " after the last tick");
                end if;
                if traps >= 2 then
                    gap := cycles - last_trap;
                    if min_gap = 0 or gap < min_gap then min_gap := gap; end if;
                    if gap > max_gap then max_gap := gap; end if;
                    if gap + MAX_LATENCY < PERIOD or gap > PERIOD + MAX_LATENCY then
                        fail("trap #" & integer'image(traps) & " " & integer'image(gap)
                            & " clock cycles after the previous one, expected " & integer'image(PERIOD)
                            & " +/- " & integer'image(MAX_LATENCY));
                    end if;
                end if;
                last_trap := cycles;
            end if;

            hit := io_we = '1' and unsigned(bus_addr(30 downto 12)) = 0 and bus_addr(11 downto 8) = "0011"
                and unsigned(bus_addr(7 downto 4)) = 0;
            sel := '1' & bus_addr(3 downto 2);
            if hit and sel = "100" then
                m_time(31 downto 0) := merge(m_time(31 downto 0), bus_wd, bus_be);
                time_wr := time_wr + 1;
            elsif hit and sel = "101" then
                m_time(63 downto 32) := merge(m_time(63 downto 32), bus_wd, bus_be);
                time_wr := time_wr + 1;
            else
                m_time := m_time + 1;
            end if;
            if hit and sel = "110" then
                m_cmp(31 downto 0) := merge(m_cmp(31 downto 0), bus_wd, bus_be);
                cmp_wr := cmp_wr + 1;
            elsif hit and sel = "111" then
                m_cmp(63 downto 32) := merge(m_cmp(63 downto 32), bus_wd, bus_be);
                cmp_wr := cmp_wr + 1;
            end if;
        end procedure;
    begin
        rst <= '1';
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until falling_edge(clk);
        rst <= '0';
        wait for 1 ns;
        while cycles < MAX_CYCLES loop
            if is_x(pc) or is_x(instr) then
                report "undefined pc/instruction: pc=0x" & to_hstring(pc) & " instr=0x" & to_hstring(instr)
                    & " after " & integer'image(cycles) & " cycles" severity failure;
            end if;
            if n_halt > 0 and (unsigned(pc) < halt_pc or unsigned(pc) > halt_pc + 8) then
                n_spec := n_spec + 1;
                n_halt := 0;
            end if;
            if (instr = HALT_BEQ or instr = HALT_JAL) and pc /= prev_pc then
                if n_halt > 0 and unsigned(pc) = halt_pc then
                    n_halt := n_halt + 1;
                else
                    halt_pc := unsigned(pc);
                    n_halt := 1;
                end if;
            end if;
            if illegal = '1' then
                report "illegal instruction in EX, fetch pc=0x" & to_hstring(pc) & " after " & integer'image(cycles)
                    & " cycles" severity failure;
            end if;
            sample;
            check_timer;
            prev_pc := pc;
            cycles := cycles + 1;
            if n_halt >= HALT_REPEATS then
                halted := true;
                exit;
            end if;
            wait until falling_edge(clk);
            wait for 1 ns;
        end loop;
        if not halted then
            report PROG & ": no halt after " & integer'image(MAX_CYCLES) & " cycles, pc=0x" & to_hstring(pc)
                severity failure;
        end if;
        for i in 1 to DRAIN loop
            wait until falling_edge(clk);
            wait for 1 ns;
            sample;
            check_timer;
            cycles := cycles + 1;
        end loop;
        if not have then
            report PROG & ": halt reached before any register write" severity failure;
        end if;

        got := last;
        if traps /= TICKS then
            fail("traps = " & integer'image(traps) & ", expected " & integer'image(TICKS));
        end if;
        if m_cmp /= ONES then
            fail("mtimecmp at the end = 0x" & to_hstring(m_cmp) & ", expected all ones (timer stopped)");
        end if;
        if led /= got(9 downto 0) then
            fail("LED = 0x" & to_hstring(led) & " but err(9:0) = 0x" & to_hstring(got(9 downto 0)));
        end if;
        for i in 0 to 31 loop
            if got(i) = '1' then
                write(names, " " & err_name(i));
            end if;
        end loop;
        if names = null then
            write(names, string'(" none"));
        end if;

        report PROG & ": halt at pc=0x" & to_hstring(halt_pc) & " after " & integer'image(cycles) & " cycles ("
            & integer'image(n_spec) & " speculative halt fetches), " & integer'image(traps) & " timer traps, gap "
            & integer'image(min_gap) & ".." & integer'image(max_gap) & " cycles, " & integer'image(time_wr)
            & " mtime writes, " & integer'image(cmp_wr) & " mtimecmp writes";
        report PROG & ": result x" & integer'image(last_rd) & " = 0x" & to_hstring(got) & ", errors:" & names.all;
        if to_integer(signed(got)) /= EXPECTED then
            fail("result " & integer'image(to_integer(signed(got))) & " /= expected " & integer'image(EXPECTED));
        end if;
        assert errors = 0
            report "tb_cpu_timer FAILED (" & integer'image(errors) & " errors)" severity failure;
        report "tb_cpu_timer PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;