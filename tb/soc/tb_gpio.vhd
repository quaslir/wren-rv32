library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_gpio is
    generic(
        N_RANDOM : natural  := 60000;
        SEED1    : positive := 3;
        SEED2    : positive := 77;
        MIN_COV  : positive := 20;
        MAX_ERR  : positive := 20
    );
end entity tb_gpio;

architecture sim of tb_gpio is
    constant T : time := 10 ns;

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal sel      : std_logic := '0';
    signal we       : std_logic := '0';
    signal reg      : std_logic_vector(5 downto 0) := (others => '0');
    signal wd       : std_logic_vector(31 downto 0) := (others => '0');
    signal be       : std_logic_vector(3 downto 0) := (others => '0');
    signal gpio_in  : std_logic_vector(31 downto 0) := (others => '0');
    signal rd       : std_logic_vector(31 downto 0);
    signal gpio_out : std_logic_vector(31 downto 0);
    signal gpio_oe  : std_logic_vector(31 downto 0);
    signal irq      : std_logic;
    signal done     : boolean := false;

    subtype word is std_logic_vector(31 downto 0);
    constant ZERO : word := (others => '0');

    type cov_id is (
        EV_RISE, EV_FALL, EV_BOTH_CFG, EV_MASKED, EV_HI_LANE, EV_AND_CLR_SAME, EV_AND_CLR_OTHER,
        PR_CLEARED, PR_CLR_PARTIAL_BE, PR_CLR_NOT_PENDING,
        W_ODR_PART, W_DIR_PART, W_SET_PART, W_CLR_PART, W_IMR_PART, W_RTSR_PART, W_FTSR_PART,
        W_NOSEL, W_NOWE, W_NOBE, W_UNDEF, W_READONLY,
        RST_MID, RST_EDGE, RST_WRITE,
        IRQ_RISE_EV, IRQ_RISE_IMR, IRQ_FALL_PR, IRQ_FALL_IMR, IRQ_FALL_RST,
        IN_CHANGE_IRQ_HELD
    );
    type cov_t is array (cov_id) of natural;
    type reg_list_t is array (natural range <>) of natural;
    constant DEFINED : reg_list_t := (0, 1, 2, 4, 5, 6, 7, 8, 9);

    function lanes(b : std_logic_vector(3 downto 0)) return word is
        variable m : word;
    begin
        for k in 0 to 3 loop
            m(8 * k + 7 downto 8 * k) := (others => b(k));
        end loop;
        return m;
    end function;

    function partial(b : std_logic_vector(3 downto 0)) return boolean is
    begin
        return b /= "0000" and b /= "1111";
    end function;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.gpio
        port map(
            clk      => clk,
            rst      => rst,
            sel      => sel,
            we       => we,
            reg      => reg,
            wd       => wd,
            be       => be,
            gpio_in  => gpio_in,
            rd       => rd,
            gpio_out => gpio_out,
            gpio_oe  => gpio_oe,
            irq      => irq
        );

    stim : process
        variable m_odr, m_dir, m_imr, m_rtsr, m_ftsr, m_pr, m_prev : word := ZERO;
        variable cov     : cov_t := (others => 0);
        variable errors, checks, cycles, writes, events : natural := 0;
        variable s1      : positive := SEED1;
        variable s2      : positive := SEED2;
        variable r       : real;
        variable cur_in  : word := ZERO;

        impure function rnd(n : positive) return natural is
        begin
            uniform(s1, s2, r);
            return integer(trunc(r * real(n))) mod n;
        end function;

        impure function rnd_vec(w : positive) return std_logic_vector is
            variable v : std_logic_vector(w - 1 downto 0);
        begin
            for i in 0 to w - 1 loop
                if rnd(2) = 1 then v(i) := '1'; else v(i) := '0'; end if;
            end loop;
            return v;
        end function;

        impure function sparse return word is
            variable v : word := ZERO;
        begin
            for i in 0 to rnd(4) loop
                v(rnd(32)) := '1';
            end loop;
            return v;
        end function;

        function model_rd(rg : natural; pin : word; odr, dir, imr, rtsr, ftsr, pr : word) return word is
        begin
            case rg is
                when 0      => return pin;
                when 1      => return odr;
                when 2      => return dir;
                when 6      => return imr;
                when 7      => return rtsr;
                when 8      => return ftsr;
                when 9      => return pr;
                when others => return ZERO;
            end case;
        end function;

        impure function m_irq return std_logic is
        begin
            if (m_pr and m_imr) /= ZERO then return '1'; end if;
            return '0';
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= MAX_ERR then
                report "ERROR cycle " & integer'image(cycles) & " @" & time'image(now) & " rst=" & std_logic'image(rst)
                    & " sel=" & std_logic'image(sel) & " we=" & std_logic'image(we) & " reg=" & integer'image(to_integer(unsigned(reg)))
                    & " be=" & to_string(be) & " wd=0x" & to_hstring(wd) & " in=0x" & to_hstring(gpio_in)
                    & " | model odr=0x" & to_hstring(m_odr) & " dir=0x" & to_hstring(m_dir) & " imr=0x" & to_hstring(m_imr)
                    & " rtsr=0x" & to_hstring(m_rtsr) & " ftsr=0x" & to_hstring(m_ftsr) & " pr=0x" & to_hstring(m_pr)
                    & ": " & msg severity warning;
            end if;
        end procedure;

        procedure check_ports(tag : string) is
        begin
            checks := checks + 3;
            if irq /= m_irq then
                fail(tag & " irq got=" & std_logic'image(irq) & " expected=" & std_logic'image(m_irq));
            end if;
            if gpio_out /= m_odr then
                fail(tag & " gpio_out got=0x" & to_hstring(gpio_out) & " expected=0x" & to_hstring(m_odr));
            end if;
            if gpio_oe /= m_dir then
                fail(tag & " gpio_oe got=0x" & to_hstring(gpio_oe) & " expected=0x" & to_hstring(m_dir));
            end if;
        end procedure;

        procedure check_rd(tag : string; rg : natural) is
            variable e : word;
        begin
            e := model_rd(rg, gpio_in, m_odr, m_dir, m_imr, m_rtsr, m_ftsr, m_pr);
            checks := checks + 1;
            if rd /= e then
                fail(tag & " rd(reg " & integer'image(rg) & ") got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(e));
            end if;
        end procedure;

        procedure sweep(rg : natural) is
        begin
            for i in DEFINED'range loop
                reg <= std_logic_vector(to_unsigned(DEFINED(i), 6));
                wait for 20 ps;
                check_rd("sweep", DEFINED(i));
                check_ports("sweep");
            end loop;
            for i in 0 to 1 loop
                reg <= std_logic_vector(to_unsigned(3 + rnd(61), 6));
                wait for 20 ps;
                check_rd("sweep", to_integer(unsigned(reg)));
            end loop;
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wait for 20 ps;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : word; b : std_logic_vector(3 downto 0); pin : word; rs : std_logic) is
            variable ev, nxt_pr, clr, m : word;
            variable o_irq : std_logic;
            variable wr    : boolean;
        begin
            wait until falling_edge(clk);
            sel <= s; we <= w; wd <= d; be <= b; gpio_in <= pin; rst <= rs;
            reg <= std_logic_vector(to_unsigned(rg, 6));
            if pin /= cur_in and m_irq = '1' then cov(IN_CHANGE_IRQ_HELD) := cov(IN_CHANGE_IRQ_HELD) + 1; end if;
            cur_in := pin;
            wait for 1 ns;
            check_rd("pre", rg);
            check_ports("pre");
            sweep(rg);
            check_rd("pre2", rg);

            ev := (pin and not m_prev and m_rtsr) or (not pin and m_prev and m_ftsr);
            m := lanes(b);
            wr := s = '1' and w = '1';
            o_irq := m_irq;
            if rs = '1' then
                if (m_odr or m_dir or m_imr or m_rtsr or m_ftsr or m_pr) /= ZERO then cov(RST_MID) := cov(RST_MID) + 1; end if;
                if ev /= ZERO then cov(RST_EDGE) := cov(RST_EDGE) + 1; end if;
                if wr and b /= "0000" then cov(RST_WRITE) := cov(RST_WRITE) + 1; end if;
                m_odr := ZERO; m_dir := ZERO; m_imr := ZERO; m_rtsr := ZERO; m_ftsr := ZERO; m_pr := ZERO;
                if o_irq = '1' then cov(IRQ_FALL_RST) := cov(IRQ_FALL_RST) + 1; end if;
            else
                if ev /= ZERO then
                    events := events + 1;
                    if (ev and pin) /= ZERO then cov(EV_RISE) := cov(EV_RISE) + 1; end if;
                    if (ev and not pin) /= ZERO then cov(EV_FALL) := cov(EV_FALL) + 1; end if;
                    if (ev and m_rtsr and m_ftsr) /= ZERO then cov(EV_BOTH_CFG) := cov(EV_BOTH_CFG) + 1; end if;
                    if (ev and not m_imr) /= ZERO then cov(EV_MASKED) := cov(EV_MASKED) + 1; end if;
                    if ev(31 downto 24) /= x"00" then cov(EV_HI_LANE) := cov(EV_HI_LANE) + 1; end if;
                end if;
                if s = '0' and w = '1' and b /= "0000" then cov(W_NOSEL) := cov(W_NOSEL) + 1; end if;
                if s = '1' and w = '0' and b /= "0000" then cov(W_NOWE) := cov(W_NOWE) + 1; end if;
                if wr and b = "0000" then cov(W_NOBE) := cov(W_NOBE) + 1; end if;
                if wr and b /= "0000" then
                    case rg is
                        when 0 => cov(W_READONLY) := cov(W_READONLY) + 1;
                        when 1 | 2 | 4 to 9 => null;
                        when others => cov(W_UNDEF) := cov(W_UNDEF) + 1;
                    end case;
                end if;
                nxt_pr := m_pr or ev;
                if wr then
                    writes := writes + 1;
                    case rg is
                        when 1 =>
                            if partial(b) then cov(W_ODR_PART) := cov(W_ODR_PART) + 1; end if;
                            m_odr := (m_odr and not m) or (d and m);
                        when 2 =>
                            if partial(b) then cov(W_DIR_PART) := cov(W_DIR_PART) + 1; end if;
                            m_dir := (m_dir and not m) or (d and m);
                        when 4 =>
                            if partial(b) then cov(W_SET_PART) := cov(W_SET_PART) + 1; end if;
                            m_odr := m_odr or (d and m);
                        when 5 =>
                            if partial(b) then cov(W_CLR_PART) := cov(W_CLR_PART) + 1; end if;
                            m_odr := m_odr and not (d and m);
                        when 6 =>
                            if partial(b) then cov(W_IMR_PART) := cov(W_IMR_PART) + 1; end if;
                            m_imr := (m_imr and not m) or (d and m);
                        when 7 =>
                            if partial(b) then cov(W_RTSR_PART) := cov(W_RTSR_PART) + 1; end if;
                            m_rtsr := (m_rtsr and not m) or (d and m);
                        when 8 =>
                            if partial(b) then cov(W_FTSR_PART) := cov(W_FTSR_PART) + 1; end if;
                            m_ftsr := (m_ftsr and not m) or (d and m);
                        when 9 =>
                            clr := d and m;
                            if (clr and ev) /= ZERO then cov(EV_AND_CLR_SAME) := cov(EV_AND_CLR_SAME) + 1; end if;
                            if clr /= ZERO and (ev and not clr) /= ZERO then cov(EV_AND_CLR_OTHER) := cov(EV_AND_CLR_OTHER) + 1; end if;
                            if (clr and m_pr and not ev) /= ZERO then cov(PR_CLEARED) := cov(PR_CLEARED) + 1; end if;
                            if partial(b) and (d and not m and m_pr) /= ZERO then
                                cov(PR_CLR_PARTIAL_BE) := cov(PR_CLR_PARTIAL_BE) + 1;
                            end if;
                            if (clr and not m_pr and not ev) /= ZERO then cov(PR_CLR_NOT_PENDING) := cov(PR_CLR_NOT_PENDING) + 1; end if;
                            nxt_pr := (m_pr and not clr) or ev;
                        when others => null;
                    end case;
                end if;
                m_pr := nxt_pr;
                if o_irq = '0' and m_irq = '1' then
                    if ev /= ZERO then cov(IRQ_RISE_EV) := cov(IRQ_RISE_EV) + 1; else cov(IRQ_RISE_IMR) := cov(IRQ_RISE_IMR) + 1; end if;
                elsif o_irq = '1' and m_irq = '0' then
                    if wr and rg = 9 then cov(IRQ_FALL_PR) := cov(IRQ_FALL_PR) + 1; else cov(IRQ_FALL_IMR) := cov(IRQ_FALL_IMR) + 1; end if;
                end if;
            end if;
            m_prev := pin;

            wait until rising_edge(clk);
            cycles := cycles + 1;
            wait for 1 ns;
            check_rd("post", rg);
            check_ports("post");
        end procedure;

        procedure idle(n : natural; pin : word) is
        begin
            for i in 1 to n loop
                cyc('0', '0', 9, ZERO, "0000", pin, '0');
            end loop;
        end procedure;

        procedure wr(rg : natural; d : word; b : std_logic_vector(3 downto 0); pin : word) is
        begin
            cyc('1', '1', rg, d, b, pin, '0');
        end procedure;

        variable v_rg  : natural;
        variable v_in  : word := ZERO;
        variable v_d   : word;
        variable v_b   : std_logic_vector(3 downto 0);
        variable v_s, v_w, v_rs : std_logic;
    begin
        cyc('0', '0', 0, ZERO, "0000", ZERO, '1');
        cyc('0', '0', 0, ZERO, "0000", ZERO, '1');
        cyc('0', '0', 0, ZERO, "0000", x"A5A5A5A5", '0');
        cyc('0', '0', 0, ZERO, "0000", x"5A5A5A5A", '0');

        wr(1, x"00000005", "1111", ZERO);
        wr(4, x"00000003", "1111", ZERO);
        wr(1, x"00000005", "1111", ZERO);
        wr(5, x"00000003", "1111", ZERO);
        wr(2, x"0000FF00", "1111", ZERO);
        wr(1, ZERO, "1111", ZERO);

        for rg in 0 to 63 loop
            for b in 0 to 15 loop
                wr(1, x"0F0F0F0F", "1111", ZERO);
                wr(2, x"F0F0F0F0", "1111", ZERO);
                wr(6, x"55AA55AA", "1111", ZERO);
                wr(7, x"AA55AA55", "1111", ZERO);
                wr(8, x"33CC33CC", "1111", ZERO);
                wr(rg, x"3C3C3C3C", std_logic_vector(to_unsigned(b, 4)), ZERO);
                cyc('0', '1', rg, x"C3C3C3C3", std_logic_vector(to_unsigned(b, 4)), ZERO, '0');
                cyc('1', '0', rg, x"C3C3C3C3", std_logic_vector(to_unsigned(b, 4)), ZERO, '0');
            end loop;
        end loop;
        cyc('0', '0', 0, ZERO, "0000", ZERO, '1');

        for bit in 0 to 31 loop
            for mode in 0 to 3 loop
                v_in := (others => '0');
                v_in(bit) := '1';
                wr(7, ZERO, "1111", ZERO);
                wr(8, ZERO, "1111", ZERO);
                wr(9, x"FFFFFFFF", "1111", ZERO);
                if mode = 0 or mode = 2 then wr(7, v_in, "1111", ZERO); end if;
                if mode = 1 or mode = 2 then wr(8, v_in, "1111", ZERO); end if;
                if mode = 3 then wr(6, v_in, "1111", ZERO); else wr(6, ZERO, "1111", ZERO); end if;
                idle(2, ZERO);
                idle(2, v_in);
                idle(2, ZERO);
                wr(6, v_in, "1111", ZERO);
                idle(1, ZERO);
                wr(9, not v_in, "1111", ZERO);
                v_b := "1111";
                v_b(bit / 8) := '0';
                wr(9, v_in, v_b, ZERO);
                wr(9, v_in, "1111", ZERO);
            end loop;
        end loop;
        cyc('0', '0', 0, ZERO, "0000", ZERO, '1');

        idle(1, x"00100000");
        wr(8, x"00100000", "1111", x"00100000");
        wr(6, x"00100000", "1111", x"00100000");
        idle(1, x"00100000");
        idle(2, ZERO);
        idle(1, x"00100000");
        wr(9, x"FFEFFFFF", "1111", x"00100000");
        wr(9, x"00100000", "1011", x"00100000");
        wr(9, x"00100000", "0100", ZERO);
        wr(9, x"00100000", "0100", x"00100000");
        wr(9, x"00100000", "0100", ZERO);
        wr(9, x"00100000", "0100", ZERO);
        wr(7, x"000000FF", "1111", ZERO);
        wr(6, x"000000FF", "1111", ZERO);
        wr(9, x"000000F0", "0001", x"0000000F");
        wr(9, x"000000FF", "0001", ZERO);
        wr(9, x"0000000F", "0001", x"000000F0");
        idle(1, ZERO);
        wr(6, ZERO, "1111", ZERO);
        wr(6, x"000000FF", "1111", ZERO);
        cyc('0', '0', 9, ZERO, "0000", x"000000FF", '1');
        cyc('1', '1', 9, x"FFFFFFFF", "1111", ZERO, '1');
        idle(2, ZERO);

        for n in 1 to N_RANDOM loop
            case rnd(16) is
                when 0          => v_rg := 0;
                when 1          => v_rg := 1;
                when 2          => v_rg := 2;
                when 3          => v_rg := 4;
                when 4          => v_rg := 5;
                when 5 | 6      => v_rg := 6;
                when 7          => v_rg := 7;
                when 8          => v_rg := 8;
                when 9 to 12    => v_rg := 9;
                when others     => v_rg := rnd(64);
            end case;
            case rnd(8) is
                when 0 to 3 => null;
                when 4 | 5  => v_in := v_in xor sparse;
                when 6      => v_in := not v_in;
                when others => v_in := rnd_vec(32);
            end case;
            case rnd(6) is
                when 0      => v_d := rnd_vec(32);
                when 1      => v_d := sparse;
                when 2      => v_d := m_pr;
                when 3      => v_d := not m_pr;
                when 4      => v_d := x"FFFFFFFF";
                when others => v_d := rnd_vec(32) and rnd_vec(32);
            end case;
            case rnd(4) is
                when 0      => v_b := "1111";
                when others => v_b := rnd_vec(4);
            end case;
            if rnd(8) = 0 then v_s := '0'; else v_s := '1'; end if;
            if rnd(6) = 0 then v_w := '0'; else v_w := '1'; end if;
            if rnd(400) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            cyc(v_s, v_w, v_rg, v_d, v_b, v_in, v_rs);
        end loop;

        for c in cov_id loop
            report "tb_gpio coverage " & cov_id'image(c) & " = " & integer'image(cov(c));
            if cov(c) < MIN_COV then
                fail("coverage " & cov_id'image(c) & " = " & integer'image(cov(c)) & " < " & integer'image(MIN_COV));
            end if;
        end loop;
        report "tb_gpio: " & integer'image(cycles) & " cycles, " & integer'image(checks) & " checks, "
            & integer'image(writes) & " writes, " & integer'image(events) & " edge events, "
            & integer'image(errors) & " errors";
        assert errors = 0 report "tb_gpio FAILED" severity failure;
        report "tb_gpio PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;
