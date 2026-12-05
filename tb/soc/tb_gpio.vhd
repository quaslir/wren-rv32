library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_gpio is
    generic(
        N_RANDOM : natural  := 50000;
        SEED1    : positive := 3;
        SEED2    : positive := 77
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
        variable m_odr  : std_logic_vector(31 downto 0) := (others => '0');
        variable m_dir  : std_logic_vector(31 downto 0) := (others => '0');
        variable m_imr  : std_logic_vector(31 downto 0) := (others => '0');
        variable m_rtsr : std_logic_vector(31 downto 0) := (others => '0');
        variable m_ftsr : std_logic_vector(31 downto 0) := (others => '0');
        variable m_pr   : std_logic_vector(31 downto 0) := (others => '0');
        variable m_prev : std_logic_vector(31 downto 0) := (others => '0');
        variable ev     : std_logic_vector(31 downto 0);
        variable exp_irq : std_logic;
        variable events : natural := 0;
        variable irqs   : natural := 0;
        variable errors : natural := 0;
        variable checks : natural := 0;
        variable writes : natural := 0;
        variable s1     : positive := SEED1;
        variable s2     : positive := SEED2;
        variable r      : real;
        variable exp_rd : std_logic_vector(31 downto 0);
        variable v_rg   : natural;
        variable v_rs   : std_logic;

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

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 20 then
                report "@" & time'image(now) & " sel=" & std_logic'image(sel) & " we=" & std_logic'image(we)
                    & " reg=" & integer'image(to_integer(unsigned(reg))) & " be=" & to_string(be) & " wd=0x"
                    & to_hstring(wd) & " in=0x" & to_hstring(gpio_in) & " rst=" & std_logic'image(rst)
                    & ": " & msg severity error;
            end if;
        end procedure;

        procedure check_out is
        begin
            case to_integer(unsigned(reg)) is
                when 0      => exp_rd := gpio_in;
                when 1      => exp_rd := m_odr;
                when 2      => exp_rd := m_dir;
                when 6      => exp_rd := m_imr;
                when 7      => exp_rd := m_rtsr;
                when 8      => exp_rd := m_ftsr;
                when 9      => exp_rd := m_pr;
                when others => exp_rd := (others => '0');
            end case;
            if (m_pr and m_imr) /= x"00000000" then exp_irq := '1'; else exp_irq := '0'; end if;
            checks := checks + 4;
            if irq /= exp_irq then
                fail("irq got=" & std_logic'image(irq) & " expected=" & std_logic'image(exp_irq)
                    & " pr=0x" & to_hstring(m_pr) & " imr=0x" & to_hstring(m_imr));
            end if;
            if rd /= exp_rd then
                fail("rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(exp_rd));
            end if;
            if gpio_out /= m_odr then
                fail("gpio_out got=0x" & to_hstring(gpio_out) & " expected=0x" & to_hstring(m_odr));
            end if;
            if gpio_oe /= m_dir then
                fail("gpio_oe got=0x" & to_hstring(gpio_oe) & " expected=0x" & to_hstring(m_dir));
            end if;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                      b : std_logic_vector(3 downto 0); pin : std_logic_vector(31 downto 0); rs : std_logic) is
            variable lo : natural;
        begin
            wait until falling_edge(clk);
            sel     <= s;
            we      <= w;
            reg     <= std_logic_vector(to_unsigned(rg, 6));
            wd      <= d;
            be      <= b;
            gpio_in <= pin;
            rst     <= rs;
            wait for 1 ns;
            check_out;
            wait until rising_edge(clk);
            ev := (pin and not m_prev and m_rtsr) or (not pin and m_prev and m_ftsr);
            m_prev := pin;
            if rs = '1' then
                m_odr := (others => '0');
                m_dir := (others => '0');
                m_imr := (others => '0');
                m_rtsr := (others => '0');
                m_ftsr := (others => '0');
                m_pr := (others => '0');
            else
                if ev /= x"00000000" then events := events + 1; end if;
                if s = '1' and w = '1' then
                writes := writes + 1;
                for k in 0 to 3 loop
                    lo := 8 * k;
                    if b(k) = '1' then
                        case rg is
                            when 1 => m_odr(lo + 7 downto lo) := d(lo + 7 downto lo);
                            when 2 => m_dir(lo + 7 downto lo) := d(lo + 7 downto lo);
                            when 4 => m_odr(lo + 7 downto lo) := m_odr(lo + 7 downto lo) or d(lo + 7 downto lo);
                            when 5 => m_odr(lo + 7 downto lo) := m_odr(lo + 7 downto lo) and not d(lo + 7 downto lo);
                            when 6 => m_imr(lo + 7 downto lo) := d(lo + 7 downto lo);
                            when 7 => m_rtsr(lo + 7 downto lo) := d(lo + 7 downto lo);
                            when 8 => m_ftsr(lo + 7 downto lo) := d(lo + 7 downto lo);
                            when 9 => m_pr(lo + 7 downto lo) := m_pr(lo + 7 downto lo) and not d(lo + 7 downto lo);
                            when others => null;
                        end case;
                    end if;
                end loop;
                end if;
                m_pr := m_pr or ev;
            end if;
            if (m_pr and m_imr) /= x"00000000" then irqs := irqs + 1; end if;
            wait for 1 ns;
            check_out;
        end procedure;
    begin
        cyc('0', '0', 0, x"00000000", "0000", x"00000000", '1');
        cyc('0', '0', 0, x"00000000", "0000", x"00000000", '1');
        cyc('0', '0', 0, x"00000000", "0000", x"A5A5A5A5", '0');
        cyc('0', '0', 0, x"00000000", "0000", x"5A5A5A5A", '0');

        cyc('1', '1', 1, x"00000005", "1111", x"00000000", '0');
        cyc('1', '1', 4, x"00000003", "1111", x"00000000", '0');
        cyc('1', '1', 1, x"00000005", "1111", x"00000000", '0');
        cyc('1', '1', 5, x"00000003", "1111", x"00000000", '0');
        cyc('1', '1', 2, x"0000FF00", "1111", x"00000000", '0');
        cyc('1', '1', 1, x"00000000", "1111", x"00000000", '0');

        for rg in 1 to 5 loop
            for b in 0 to 15 loop
                cyc('1', '1', 1, x"0F0F0F0F", "1111", x"00000000", '0');
                cyc('1', '1', 2, x"F0F0F0F0", "1111", x"00000000", '0');
                cyc('1', '1', rg, x"3C3C3C3C", std_logic_vector(to_unsigned(b, 4)), x"00000000", '0');
                cyc('0', '0', 1, x"00000000", "0000", x"00000000", '0');
                cyc('0', '0', 2, x"00000000", "0000", x"00000000", '0');
            end loop;
        end loop;

        cyc('1', '1', 1, x"12345678", "1111", x"00000000", '0');
        cyc('1', '1', 2, x"9ABCDEF0", "1111", x"00000000", '0');
        cyc('0', '1', 1, x"FFFFFFFF", "1111", x"00000000", '0');
        cyc('1', '0', 1, x"FFFFFFFF", "1111", x"00000000", '0');
        cyc('0', '1', 4, x"FFFFFFFF", "1111", x"00000000", '0');
        cyc('0', '1', 5, x"FFFFFFFF", "1111", x"00000000", '0');
        cyc('0', '1', 2, x"FFFFFFFF", "1111", x"00000000", '0');
        for g in 0 to 63 loop
            cyc('1', '1', g, x"FFFFFFFF", "1111", x"C3C3C3C3", '0');
            cyc('1', '1', 1, x"12345678", "1111", x"00000000", '0');
            cyc('1', '1', 2, x"9ABCDEF0", "1111", x"00000000", '0');
        end loop;
        for g in 0 to 63 loop
            cyc('1', '1', g, x"00000000", "1111", x"3C3C3C3C", '0');
            cyc('1', '1', 1, x"12345678", "1111", x"00000000", '0');
            cyc('1', '1', 2, x"9ABCDEF0", "1111", x"00000000", '0');
        end loop;
        cyc('0', '0', 0, x"00000000", "0000", x"00000000", '1');

        cyc('0', '0', 0, x"00000000", "0000", x"00100000", '0');
        cyc('1', '1', 8, x"00100000", "1111", x"00100000", '0');
        cyc('1', '1', 6, x"00100000", "1111", x"00100000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00100000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00100000", '0');
        cyc('1', '1', 9, x"FFEFFFFF", "1111", x"00100000", '0');
        cyc('1', '1', 9, x"00100000", "1011", x"00100000", '0');
        cyc('1', '1', 9, x"00100000", "0100", x"00100000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00100000", '0');

        cyc('1', '1', 7, x"0000000F", "1111", x"00000000", '0');
        cyc('1', '1', 8, x"000000F0", "1111", x"00000000", '0');
        cyc('1', '1', 6, x"00000005", "1111", x"00000000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"000000FF", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000000", '0');
        cyc('1', '1', 6, x"0000000F", "1111", x"00000000", '0');
        cyc('1', '1', 6, x"000000FF", "1111", x"00000000", '0');
        cyc('1', '1', 6, x"00000000", "1111", x"00000000", '0');
        cyc('1', '1', 9, x"FFFFFFFF", "1111", x"00000000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000001", '0');
        cyc('1', '1', 9, x"00000001", "1111", x"00000000", '0');
        cyc('1', '1', 9, x"00000001", "1111", x"00000001", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000001", '0');
        cyc('1', '1', 7, x"00000000", "1111", x"00000000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000001", '0');
        cyc('1', '1', 7, x"00000001", "1111", x"00000000", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000001", '0');
        cyc('1', '1', 6, x"00000001", "1111", x"00000001", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000001", '0');
        cyc('0', '0', 0, x"00000000", "0000", x"00000000", '1');
        cyc('0', '0', 9, x"00000000", "0000", x"FFFFFFFF", '0');
        cyc('0', '0', 9, x"00000000", "0000", x"00000000", '0');
        for g in 6 to 9 loop
            cyc('1', '1', g, x"FFFFFFFF", "1111", x"00000000", '0');
            cyc('0', '0', g, x"00000000", "0000", x"00000000", '0');
        end loop;
        cyc('0', '0', 0, x"00000000", "0000", x"00000000", '1');

        for n in 1 to N_RANDOM loop
            case rnd(12) is
                when 0      => v_rg := 0;
                when 1      => v_rg := 1;
                when 2      => v_rg := 2;
                when 3      => v_rg := 4;
                when 4      => v_rg := 5;
                when 5      => v_rg := 6;
                when 6      => v_rg := 7;
                when 7      => v_rg := 8;
                when 8 | 9  => v_rg := 9;
                when others => v_rg := rnd(64);
            end case;
            if rnd(200) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            cyc(rnd_vec(1)(0), rnd_vec(1)(0), v_rg, rnd_vec(32), rnd_vec(4), rnd_vec(32), v_rs);
        end loop;

        report "tb_gpio: " & integer'image(checks) & " checks, " & integer'image(writes) & " writes, "
            & integer'image(events) & " edge events, " & integer'image(irqs) & " irq cycles, "
            & integer'image(errors) & " errors";
        assert errors = 0 report "tb_gpio FAILED" severity failure;
        report "tb_gpio PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;