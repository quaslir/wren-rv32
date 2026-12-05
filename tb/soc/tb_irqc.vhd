library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_irqc is
    generic(
        N_RANDOM : natural  := 50000;
        SEED1    : positive := 11;
        SEED2    : positive := 59;
        MIN_COV  : positive := 20;
        MAX_ERR  : positive := 20
    );
end entity tb_irqc;

architecture sim of tb_irqc is
    constant T : time := 10 ns;

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal sel      : std_logic := '0';
    signal we       : std_logic := '0';
    signal reg      : std_logic_vector(5 downto 0) := (others => '0');
    signal wd       : std_logic_vector(31 downto 0) := (others => '0');
    signal be       : std_logic_vector(3 downto 0) := (others => '0');
    signal gpio_irq : std_logic := '0';
    signal rx_irq   : std_logic := '0';
    signal rd       : std_logic_vector(31 downto 0);
    signal irq      : std_logic;
    signal done     : boolean := false;

    type cov_id is (
        SRC_GPIO_RX_BOTH, SRC_ALL3, IRQ_ONLY_GPIO, IRQ_ONLY_RX, IRQ_ONLY_SOFT, PENDING_MASKED, IRQ_MULTI,
        W_EN, W_SOFT_SET, W_SOFT_CLR, W_EN_NO_BE0, W_SOFT_NO_BE0, W_NOSEL, W_NOWE, W_PENDING, W_UNDEF,
        W_EN_HIGH_BITS, W_SOFT_HIGH_BITS, RST_MID, RST_WRITE, SRC_CHANGE_MIDCYCLE, IRQ_RISE, IRQ_FALL
    );
    type cov_t is array (cov_id) of natural;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.irqc
        port map(
            clk      => clk,
            rst      => rst,
            sel      => sel,
            we       => we,
            reg      => reg,
            wd       => wd,
            be       => be,
            gpio_irq => gpio_irq,
            rx_irq   => rx_irq,
            rd       => rd,
            irq      => irq
        );

    stim : process
        variable m_en   : std_logic_vector(2 downto 0) := (others => '0');
        variable m_soft : std_logic := '0';
        variable cov    : cov_t := (others => 0);
        variable errors, checks, cycles : natural := 0;
        variable s1     : positive := SEED1;
        variable s2     : positive := SEED2;
        variable r      : real;
        variable last_irq : std_logic := '0';

        impure function rnd(n : positive) return natural is
        begin
            uniform(s1, s2, r);
            return integer(trunc(r * real(n))) mod n;
        end function;

        impure function rbit return std_logic is
        begin
            if rnd(2) = 1 then return '1'; end if;
            return '0';
        end function;

        impure function rnd_vec(w : positive) return std_logic_vector is
            variable v : std_logic_vector(w - 1 downto 0);
        begin
            for i in 0 to w - 1 loop
                v(i) := rbit;
            end loop;
            return v;
        end function;

        impure function pend return std_logic_vector is
        begin
            return m_soft & rx_irq & gpio_irq;
        end function;

        impure function m_irq return std_logic is
        begin
            if (pend and m_en) /= "000" then return '1'; end if;
            return '0';
        end function;

        impure function model_rd(rg : natural) return std_logic_vector is
        begin
            case rg is
                when 0      => return (31 downto 3 => '0') & pend;
                when 1      => return (31 downto 3 => '0') & m_en;
                when 2      => return (31 downto 1 => '0') & m_soft;
                when others => return x"00000000";
            end case;
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= MAX_ERR then
                report "ERROR cycle " & integer'image(cycles) & " @" & time'image(now) & " rst=" & std_logic'image(rst)
                    & " sel=" & std_logic'image(sel) & " we=" & std_logic'image(we)
                    & " reg=" & integer'image(to_integer(unsigned(reg))) & " be=" & to_string(be) & " wd=0x"
                    & to_hstring(wd) & " gpio_irq=" & std_logic'image(gpio_irq) & " rx_irq=" & std_logic'image(rx_irq)
                    & " | model enable=" & to_string(m_en) & " soft=" & std_logic'image(m_soft)
                    & ": " & msg severity warning;
            end if;
        end procedure;

        procedure check(tag : string) is
            variable e : std_logic_vector(31 downto 0);
        begin
            e := model_rd(to_integer(unsigned(reg)));
            checks := checks + 2;
            if rd /= e then
                fail(tag & " rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(e));
            end if;
            if irq /= m_irq then
                fail(tag & " irq got=" & std_logic'image(irq) & " expected=" & std_logic'image(m_irq));
            end if;
        end procedure;

        procedure sweep(rg : natural) is
        begin
            for i in 0 to 3 loop
                if i = 3 then
                    reg <= std_logic_vector(to_unsigned(3 + rnd(61), 6));
                else
                    reg <= std_logic_vector(to_unsigned(i, 6));
                end if;
                wait for 20 ps;
                check("sweep");
            end loop;
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wait for 20 ps;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                      b : std_logic_vector(3 downto 0); g, x, rs : std_logic; g2, x2 : std_logic) is
            variable p : std_logic_vector(2 downto 0);
            variable act : boolean;
        begin
            wait until falling_edge(clk);
            sel <= s; we <= w; wd <= d; be <= b; gpio_irq <= g; rx_irq <= x; rst <= rs;
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wait for 1 ns;
            check("pre");
            sweep(rg);
            if g2 /= g or x2 /= x then
                cov(SRC_CHANGE_MIDCYCLE) := cov(SRC_CHANGE_MIDCYCLE) + 1;
                gpio_irq <= g2;
                rx_irq <= x2;
                wait for 1 ns;
                check("mid");
                sweep(rg);
            end if;

            p := pend;
            if p(1 downto 0) = "11" then cov(SRC_GPIO_RX_BOTH) := cov(SRC_GPIO_RX_BOTH) + 1; end if;
            if p = "111" then cov(SRC_ALL3) := cov(SRC_ALL3) + 1; end if;
            case p and m_en is
                when "001" => cov(IRQ_ONLY_GPIO) := cov(IRQ_ONLY_GPIO) + 1;
                when "010" => cov(IRQ_ONLY_RX) := cov(IRQ_ONLY_RX) + 1;
                when "100" => cov(IRQ_ONLY_SOFT) := cov(IRQ_ONLY_SOFT) + 1;
                when "000" => if p /= "000" then cov(PENDING_MASKED) := cov(PENDING_MASKED) + 1; end if;
                when others => cov(IRQ_MULTI) := cov(IRQ_MULTI) + 1;
            end case;
            if m_irq /= last_irq then
                if m_irq = '1' then cov(IRQ_RISE) := cov(IRQ_RISE) + 1; else cov(IRQ_FALL) := cov(IRQ_FALL) + 1; end if;
            end if;
            last_irq := m_irq;

            act := s = '1' and w = '1';
            if rs = '1' then
                if m_en /= "000" or m_soft = '1' then cov(RST_MID) := cov(RST_MID) + 1; end if;
                if act and b(0) = '1' then cov(RST_WRITE) := cov(RST_WRITE) + 1; end if;
                m_en := (others => '0');
                m_soft := '0';
            else
                if s = '0' and w = '1' and b(0) = '1' then cov(W_NOSEL) := cov(W_NOSEL) + 1; end if;
                if s = '1' and w = '0' and b(0) = '1' then cov(W_NOWE) := cov(W_NOWE) + 1; end if;
                if act then
                    case rg is
                        when 0 => cov(W_PENDING) := cov(W_PENDING) + 1;
                        when 1 =>
                            if b(0) = '0' and b /= "0000" and d(2 downto 0) /= m_en then cov(W_EN_NO_BE0) := cov(W_EN_NO_BE0) + 1; end if;
                        when 2 =>
                            if b(0) = '0' and b /= "0000" and d(0) /= m_soft then cov(W_SOFT_NO_BE0) := cov(W_SOFT_NO_BE0) + 1; end if;
                        when others => cov(W_UNDEF) := cov(W_UNDEF) + 1;
                    end case;
                end if;
                if act and b(0) = '1' then
                    if rg = 1 then
                        cov(W_EN) := cov(W_EN) + 1;
                        if d(31 downto 3) /= (31 downto 3 => '0') then cov(W_EN_HIGH_BITS) := cov(W_EN_HIGH_BITS) + 1; end if;
                        m_en := d(2 downto 0);
                    elsif rg = 2 then
                        if d(0) = '1' then cov(W_SOFT_SET) := cov(W_SOFT_SET) + 1; else cov(W_SOFT_CLR) := cov(W_SOFT_CLR) + 1; end if;
                        if d(31 downto 1) /= (31 downto 1 => '0') then cov(W_SOFT_HIGH_BITS) := cov(W_SOFT_HIGH_BITS) + 1; end if;
                        m_soft := d(0);
                    end if;
                end if;
            end if;
            wait until rising_edge(clk);
            cycles := cycles + 1;
            wait for 1 ns;
            check("post");
        end procedure;

        procedure c(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                    b : std_logic_vector(3 downto 0); g, x, rs : std_logic) is
        begin
            cyc(s, w, rg, d, b, g, x, rs, g, x);
        end procedure;

        variable v_rg : natural;
        variable v_rs, v_g, v_x : std_logic;
    begin
        c('0', '0', 0, x"00000000", "0000", '1', '1', '1');
        c('0', '0', 0, x"00000000", "0000", '1', '1', '1');
        c('0', '0', 0, x"00000000", "0000", '1', '1', '0');
        c('0', '0', 0, x"00000000", "0000", '0', '0', '0');

        for g in 0 to 1 loop
            for x in 0 to 1 loop
                for e in 0 to 7 loop
                    c('1', '1', 1, std_logic_vector(to_unsigned(e, 32)), "0001", '0', '0', '0');
                    c('0', '0', 0, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    c('0', '0', 1, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    c('1', '1', 2, x"00000001", "0001", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    c('0', '0', 0, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    c('0', '0', 2, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    c('1', '1', 2, x"00000000", "0001", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    c('0', '0', 0, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                end loop;
            end loop;
        end loop;

        for rg in 0 to 63 loop
            for b in 0 to 15 loop
                c('1', '1', 1, x"00000005", "0001", '0', '0', '0');
                c('1', '1', 2, x"00000000", "0001", '0', '0', '0');
                c('1', '1', rg, x"FFFFFFFA", std_logic_vector(to_unsigned(b, 4)), '1', '0', '0');
                c('0', '1', rg, x"FFFFFFFF", std_logic_vector(to_unsigned(b, 4)), '0', '1', '0');
                c('1', '0', rg, x"FFFFFFFF", std_logic_vector(to_unsigned(b, 4)), '1', '1', '0');
            end loop;
        end loop;

        c('1', '1', 1, x"00000007", "0001", '0', '0', '0');
        c('1', '1', 2, x"00000001", "0001", '0', '0', '0');
        c('0', '0', 2, x"00000000", "0000", '1', '1', '1');
        c('0', '0', 1, x"00000000", "0000", '1', '1', '0');
        c('1', '1', 1, x"00000007", "0001", '1', '1', '1');
        c('1', '1', 2, x"00000001", "0001", '1', '1', '1');
        c('0', '0', 0, x"00000000", "0000", '1', '1', '0');

        for n in 1 to N_RANDOM loop
            case rnd(8) is
                when 0 | 1  => v_rg := 0;
                when 2 | 3  => v_rg := 1;
                when 4 | 5  => v_rg := 2;
                when others => v_rg := rnd(64);
            end case;
            if rnd(300) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            v_g := rbit;
            v_x := rbit;
            if rnd(4) = 0 then
                cyc(rbit, rbit, v_rg, rnd_vec(32), rnd_vec(4), v_g, v_x, v_rs, rbit, rbit);
            else
                cyc(rbit, rbit, v_rg, rnd_vec(32), rnd_vec(4), v_g, v_x, v_rs, v_g, v_x);
            end if;
        end loop;

        for k in cov_id loop
            report "tb_irqc coverage " & cov_id'image(k) & " = " & integer'image(cov(k));
            if cov(k) < MIN_COV then
                fail("coverage " & cov_id'image(k) & " = " & integer'image(cov(k)) & " < " & integer'image(MIN_COV));
            end if;
        end loop;
        report "tb_irqc: " & integer'image(cycles) & " cycles, " & integer'image(checks) & " checks, "
            & integer'image(errors) & " errors";
        assert errors = 0 report "tb_irqc FAILED" severity failure;
        report "tb_irqc PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;
