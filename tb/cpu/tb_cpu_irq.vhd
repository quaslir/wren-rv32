library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_cpu_irq is
    generic(
        PROG       : string   := "build/irq/irq.hex";
        EXPECTED   : integer  := 0;
        MEM_DEPTH  : positive := 1024;
        MAX_CYCLES : positive := 2000000;
        MIN_GAP    : positive := 300;
        MAX_GAP    : positive := 1500;
        N_SW       : natural  := 10;
        SEED       : positive := 1;
        HALT_REPEATS : positive := 3;
        DRAIN      : natural  := 6
    );
end entity tb_cpu_irq;

architecture sim of tb_cpu_irq is
    constant T        : time := 10 ns;
    constant HALT_BEQ : std_logic_vector(31 downto 0) := x"00000063";
    constant HALT_JAL : std_logic_vector(31 downto 0) := x"0000006F";

    signal clk    : std_logic := '0';
    signal rst    : std_logic := '1';
    signal btn    : std_logic := '0';
    signal gpio_in  : std_logic_vector(31 downto 0) := (others => '0');
    signal result : std_logic_vector(31 downto 0);
    signal gpio_out : std_logic_vector(31 downto 0);
    signal done   : boolean := false;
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
            btn    => btn,
            gpio_in  => gpio_in,
            result => result,
            gpio_out => gpio_out,
            gpio_oe  => open
        );

    stim : process
        alias pc       is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr    is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal  is <<signal dut.illegal : std_logic>>;
        alias take_irq is <<signal dut.CORE.datapath_inst.csr_inst.take_irq : std_logic>>;
        alias reg_write is <<signal dut.CORE.datapath_inst.reg_write : std_logic>>;
        alias rd_w      is <<signal dut.CORE.datapath_inst.rd_w      : std_logic_vector(4 downto 0)>>;
        alias result_w  is <<signal dut.CORE.datapath_inst.result_w  : std_logic_vector(31 downto 0)>>;
        variable s1      : positive := SEED;
        variable s2      : positive := SEED * 7 + 3;
        variable r       : real;
        variable cycles  : natural := 0;
        variable pulses  : natural := 0;
        variable traps   : natural := 0;
        variable gap     : natural := 0;
        variable hold    : natural := 0;
        variable last    : std_logic_vector(31 downto 0) := (others => '0');
        variable halted  : boolean := false;
        variable stopped : boolean := false;
        variable started : boolean := false;
        variable got     : integer;
        variable errors  : natural := 0;
        variable first_pulse_cycle : natural := 0;
        variable last_rd : natural := 0;
        variable have    : boolean := false;
        variable halt_pc : unsigned(31 downto 0) := (others => '0');
        variable prev_pc : std_logic_vector(31 downto 0) := (others => '1');
        variable n_halt  : natural := 0;
        variable n_spec  : natural := 0;

        procedure sample is
        begin
            if reg_write = '1' and rd_w /= "00000" then
                last := result_w;
                last_rd := to_integer(unsigned(rd_w));
                have := true;
            end if;
            if take_irq = '1' then
                traps := traps + 1;
            end if;
        end procedure;

        impure function rnd(lo, hi : natural) return natural is
        begin
            uniform(s1, s2, r);
            return lo + integer(floor(r * real(hi - lo + 1))) mod (hi - lo + 1);
        end function;
    begin
        rst <= '1';
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        wait until falling_edge(clk);
        rst <= '0';
        wait for 1 ns;
        gap := rnd(1, MIN_GAP);
        while cycles < MAX_CYCLES loop
            if is_x(pc) or is_x(instr) then
                report "undefined pc/instruction: pc=0x" & to_hstring(pc) & " instr=0x" & to_hstring(instr) severity failure;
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
            prev_pc := pc;

            if not started and gpio_out(1) = '1' and gpio_out(0) = '0' then
                started := true;
            end if;
            if started and not stopped and gpio_out(0) = '1' then
                stopped := true;
                btn <= '0';
                hold := 0;
                gpio_in(19 downto 10) <= std_logic_vector(to_unsigned(pulses, 10));
            end if;
            if started and not stopped then
                if hold > 0 then
                    hold := hold - 1;
                    if hold = 0 then
                        btn <= '0';
                    end if;
                elsif gap > 0 then
                    gap := gap - 1;
                else
                    btn <= '1';
                    pulses := pulses + 1;
                    if pulses = 1 then first_pulse_cycle := cycles; end if;
                    hold := rnd(1, 40);
                    gap := rnd(MIN_GAP, MAX_GAP);
                end if;
            end if;

            cycles := cycles + 1;
            if n_halt >= HALT_REPEATS then
                halted := true;
                exit;
            end if;
            wait until falling_edge(clk);
            wait for 1 ns;
        end loop;
        for i in 1 to DRAIN loop
            wait until falling_edge(clk);
            wait for 1 ns;
            sample;
        end loop;
        if not have then
            report PROG & ": halt reached before any register write" severity failure;
        end if;

        if not halted then
            report PROG & ": no halt after " & integer'image(MAX_CYCLES) & " cycles, pc=0x" & to_hstring(pc) severity failure;
        end if;
        if not started or not stopped then
            report "program did not signal phases on LED (started=" & boolean'image(started) & ", stopped=" &
                   boolean'image(stopped) & ")" severity error;
            errors := errors + 1;
        end if;
        if pulses > 1023 then
            report "too many pulses for 10-bit SW: " & integer'image(pulses) severity error;
            errors := errors + 1;
        end if;
        if pulses = 0 then
            report "no button pulses were generated" severity error;
            errors := errors + 1;
        end if;
        if traps /= pulses + N_SW then
            report "traps=" & integer'image(traps) & " but pulses+N_SW=" & integer'image(pulses + N_SW) severity error;
            errors := errors + 1;
        end if;
        got := to_integer(signed(last));
        report PROG & " seed " & integer'image(SEED) & ": halt at pc=0x" & to_hstring(halt_pc) & " after "
               & integer'image(cycles) & " cycles (" & integer'image(n_spec) & " speculative halt fetches), "
               & integer'image(pulses) & " button presses, " & integer'image(traps) & " traps, result=x" & integer'image(last_rd)
               & "=" & integer'image(got) & " (0x" & to_hstring(last) & "), expected=" & integer'image(EXPECTED);
        if got /= EXPECTED then
            report "result mismatch" severity error;
            errors := errors + 1;
        end if;
        assert errors = 0 report "tb_cpu_irq FAILED" severity failure;
        report "tb_cpu_irq PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;