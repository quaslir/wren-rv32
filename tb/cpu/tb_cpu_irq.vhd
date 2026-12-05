library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_cpu_irq is
    generic(
        PROG         : string   := "build/irq/irq.hex";
        EXPECTED     : integer  := 0;
        MEM_DEPTH    : positive := 1024;
        MAX_CYCLES   : positive := 3000000;
        MIN_GAP      : positive := 200;
        MAX_GAP      : positive := 1200;
        N_SW         : natural  := 10;
        SEED         : positive := 1;
        HALT_REPEATS : positive := 3;
        DRAIN        : natural  := 6;
        MAX_LATENCY  : positive := 400;
        AIM_TIMEOUT  : positive := 3000;
        MIN_PRESSES  : natural  := 20;
        MIN_VICTIM   : natural  := 1
    );
end entity tb_cpu_irq;

architecture sim of tb_cpu_irq is
    constant T        : time := 10 ns;
    constant HALT_BEQ : std_logic_vector(31 downto 0) := x"00000063";
    constant HALT_JAL : std_logic_vector(31 downto 0) := x"0000006F";
    constant MRET     : std_logic_vector(31 downto 0) := x"30200073";
    constant KEY      : natural := 20;

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal gpio_in  : std_logic_vector(31 downto 0) := (KEY => '1', others => '0');
    signal gpio_out : std_logic_vector(31 downto 0);
    signal done     : boolean := false;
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
            gpio_oe  => open
        );

    stim : process
        alias pc          is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr       is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal     is <<signal dut.illegal : std_logic>>;
        alias instr_d     is <<signal dut.CORE.instr_d : std_logic_vector(31 downto 0)>>;
        alias take_irq    is <<signal dut.CORE.datapath_inst.csr_inst.take_irq : std_logic>>;
        alias mie_bit     is <<signal dut.CORE.datapath_inst.csr_inst.mie_bit : std_logic>>;
        alias load_e      is <<signal dut.CORE.controller_inst.load_e : std_logic>>;
        alias mem_write_e is <<signal dut.CORE.controller_inst.mem_write_e : std_logic>>;
        alias branch_e    is <<signal dut.CORE.controller_inst.branch_e : std_logic>>;
        alias jump_e      is <<signal dut.CORE.controller_inst.jump_e : std_logic>>;
        alias mret_e      is <<signal dut.CORE.controller_inst.mret_e : std_logic>>;
        alias csr_we_e    is <<signal dut.CORE.controller_inst.csr_we_e : std_logic>>;
        alias valid_e     is <<signal dut.CORE.controller_inst.valid_e_raw : std_logic>>;
        alias pr          is <<signal dut.mmio_inst.gpio_inst.pr : std_logic_vector(31 downto 0)>>;
        alias pending     is <<signal dut.mmio_inst.irqc_inst.pending : std_logic_vector(2 downto 0)>>;
        alias cpu_irq     is <<signal dut.irq : std_logic>>;
        alias reg_write   is <<signal dut.CORE.datapath_inst.reg_write : std_logic>>;
        alias rd_w        is <<signal dut.CORE.datapath_inst.rd_w : std_logic_vector(4 downto 0)>>;
        alias result_w    is <<signal dut.CORE.datapath_inst.result_w : std_logic_vector(31 downto 0)>>;

        type state_t is (Wait_gap, Aim, Low);
        type cls_t is (C_ANY, C_LOAD, C_STORE, C_BRANCH, C_JUMP, C_CSR, C_MRET);
        type cnt_t is array (cls_t) of natural;

        variable s1      : positive := SEED;
        variable s2      : positive := SEED * 7 + 3;
        variable r       : real;
        variable cycles  : natural := 0;
        variable pulses  : natural := 0;
        variable traps, soft_traps, gpio_traps : natural := 0;
        variable clears  : natural := 0;
        variable st      : state_t := Wait_gap;
        variable target  : cls_t := C_ANY;
        variable gap, hold, aim_t : natural := 0;
        variable pr_age  : natural := 0;
        variable pr_prev : std_logic := '0';
        variable irq_prev : std_logic := '0';
        variable last    : std_logic_vector(31 downto 0) := (others => '0');
        variable halted, stopped, started, have : boolean := false;
        variable got     : integer;
        variable errors  : natural := 0;
        variable last_rd : natural := 0;
        variable halt_pc : unsigned(31 downto 0) := (others => '0');
        variable prev_pc : std_logic_vector(31 downto 0) := (others => '1');
        variable n_halt, n_spec : natural := 0;
        variable aimed, aim_hit, aim_timeouts : cnt_t := (others => 0);
        variable v_load, v_store, v_branch, v_jump, v_csr, v_bubble, at_mret, in_handler : natural := 0;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 20 then
                report "ERROR cycle " & integer'image(cycles) & " pc=0x" & to_hstring(pc) & " instr_d=0x" & to_hstring(instr_d)
                    & " key=" & std_logic'image(gpio_in(KEY)) & " pr=0x" & to_hstring(pr) & " pending=" & to_string(pending)
                    & " presses=" & integer'image(pulses) & ": " & msg severity warning;
            end if;
        end procedure;

        impure function rnd(lo, hi : natural) return natural is
        begin
            uniform(s1, s2, r);
            return lo + integer(floor(r * real(hi - lo + 1))) mod (hi - lo + 1);
        end function;

        function cls_of(i : std_logic_vector(31 downto 0)) return cls_t is
        begin
            if i = MRET then return C_MRET; end if;
            case i(6 downto 0) is
                when "0000011" => return C_LOAD;
                when "0100011" => return C_STORE;
                when "1100011" => return C_BRANCH;
                when "1101111" | "1100111" => return C_JUMP;
                when "1110011" =>
                    if i(14 downto 12) /= "000" then return C_CSR; end if;
                    return C_ANY;
                when others => return C_ANY;
            end case;
        end function;

        procedure sample is
        begin
            if reg_write = '1' and rd_w /= "00000" then
                last := result_w;
                last_rd := to_integer(unsigned(rd_w));
                have := true;
            end if;
            if take_irq = '1' then
                traps := traps + 1;
                if pending(2) = '1' then soft_traps := soft_traps + 1; end if;
                if pending(0) = '1' then gpio_traps := gpio_traps + 1; end if;
                if pending(1) = '1' then fail("trap with UART pending, uart_rx is idle"); end if;
                if pending = "000" then fail("trap without pending source"); end if;
                if valid_e /= '1' then fail("trap taken on a bubble"); end if;
                if load_e = '1' then v_load := v_load + 1;
                elsif mem_write_e = '1' then v_store := v_store + 1;
                elsif branch_e = '1' then v_branch := v_branch + 1;
                elsif jump_e = '1' then v_jump := v_jump + 1;
                elsif csr_we_e = '1' then v_csr := v_csr + 1;
                end if;
            end if;
            if cpu_irq = '1' and irq_prev = '0' then
                if mret_e = '1' and valid_e = '1' then at_mret := at_mret + 1; end if;
                if mie_bit = '0' then in_handler := in_handler + 1; end if;
            end if;
            irq_prev := cpu_irq;
            if pr(KEY) = '1' then
                pr_age := pr_age + 1;
                if pr_age = MAX_LATENCY then
                    fail("PR(KEY1) not cleared by the handler within " & integer'image(MAX_LATENCY) & " cycles");
                end if;
            elsif pr_prev = '1' then
                clears := clears + 1;
                pr_age := 0;
            end if;
            pr_prev := pr(KEY);
        end procedure;

        procedure press is
        begin
            gpio_in(KEY) <= '0';
            pulses := pulses + 1;
            if clears /= pulses - 1 then
                fail("press " & integer'image(pulses) & " while only " & integer'image(clears) & " earlier presses were cleared");
            end if;
            st := Low;
            if rnd(0, 3) = 0 then
                target := C_MRET;
                hold := rnd(1, 3);
            else
                target := cls_t'val(rnd(0, 4));
                hold := rnd(1, 40);
            end if;
            gap := rnd(MIN_GAP, MAX_GAP);
            aimed(target) := aimed(target) + 1;
        end procedure;

        impure function can_press return boolean is
        begin
            return gpio_in(KEY) = '1' and pr(KEY) = '0' and clears = pulses
                   and (target = C_MRET or mie_bit = '1');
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
                gpio_in(KEY) <= '1';
                gpio_in(19 downto 10) <= std_logic_vector(to_unsigned(pulses, 10));
            end if;
            if started and not stopped then
                case st is
                    when Low =>
                        if hold > 0 then hold := hold - 1; end if;
                        if hold = 0 then
                            gpio_in(KEY) <= '1';
                            if target = C_MRET then st := Aim; aim_t := 0; else st := Wait_gap; end if;
                        end if;
                    when Wait_gap =>
                        if gap > 0 then
                            gap := gap - 1;
                        else
                            st := Aim;
                            aim_t := 0;
                        end if;
                    when Aim =>
                        aim_t := aim_t + 1;
                        if can_press and (target = C_ANY or cls_of(instr_d) = target) then
                            aim_hit(target) := aim_hit(target) + 1;
                            press;
                        elsif aim_t >= AIM_TIMEOUT and gpio_in(KEY) = '1' and pr(KEY) = '0' and clears = pulses
                              and mie_bit = '1' then
                            aim_timeouts(target) := aim_timeouts(target) + 1;
                            target := C_ANY;
                            press;
                        end if;
                end case;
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
            fail("program did not signal phases on LED (started=" & boolean'image(started) & ", stopped="
                 & boolean'image(stopped) & ")");
        end if;
        if pulses > 1023 then fail("too many presses for 10-bit SW: " & integer'image(pulses)); end if;
        if pulses < MIN_PRESSES then fail("coverage: presses " & integer'image(pulses) & " < " & integer'image(MIN_PRESSES)); end if;
        if soft_traps /= N_SW then
            fail("soft traps " & integer'image(soft_traps) & " /= " & integer'image(N_SW));
        end if;
        if gpio_traps /= pulses then
            fail("gpio traps " & integer'image(gpio_traps) & " /= presses " & integer'image(pulses));
        end if;
        if clears /= pulses then
            fail("PR(KEY1) set/clear cycles " & integer'image(clears) & " /= presses " & integer'image(pulses));
        end if;
        if traps /= pulses + N_SW then
            fail("traps " & integer'image(traps) & " /= presses+N_SW " & integer'image(pulses + N_SW));
        end if;
        if v_load < MIN_VICTIM then fail("coverage: irq on load in EX " & integer'image(v_load)); end if;
        if v_store < MIN_VICTIM then fail("coverage: irq on store in EX " & integer'image(v_store)); end if;
        if v_branch < MIN_VICTIM then fail("coverage: irq on branch in EX " & integer'image(v_branch)); end if;
        if v_jump < MIN_VICTIM then fail("coverage: irq on jump in EX " & integer'image(v_jump)); end if;
        if at_mret < MIN_VICTIM then fail("coverage: irq raised while mret in EX " & integer'image(at_mret)); end if;
        got := to_integer(signed(last));
        report PROG & " seed " & integer'image(SEED) & ": halt at pc=0x" & to_hstring(halt_pc) & " after "
               & integer'image(cycles) & " cycles, presses=" & integer'image(pulses) & " traps=" & integer'image(traps)
               & " (soft " & integer'image(soft_traps) & ", gpio " & integer'image(gpio_traps) & "), PR clears="
               & integer'image(clears) & ", victims: load=" & integer'image(v_load) & " store=" & integer'image(v_store)
               & " branch=" & integer'image(v_branch) & " jump=" & integer'image(v_jump) & " csr=" & integer'image(v_csr)
               & ", irq at mret=" & integer'image(at_mret) & ", irq inside handler=" & integer'image(in_handler)
               & ", aim hits load/store/branch/jump/csr/mret=" & integer'image(aim_hit(C_LOAD)) & "/"
               & integer'image(aim_hit(C_STORE)) & "/" & integer'image(aim_hit(C_BRANCH)) & "/"
               & integer'image(aim_hit(C_JUMP)) & "/" & integer'image(aim_hit(C_CSR)) & "/" & integer'image(aim_hit(C_MRET))
               & ", result=x" & integer'image(last_rd) & "=" & integer'image(got) & " (0x" & to_hstring(last)
               & "), expected=" & integer'image(EXPECTED);
        if got /= EXPECTED then
            fail("result " & integer'image(got) & " /= expected " & integer'image(EXPECTED));
        end if;
        assert errors = 0 report "tb_cpu_irq FAILED (" & integer'image(errors) & " errors)" severity failure;
        report "tb_cpu_irq PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;
