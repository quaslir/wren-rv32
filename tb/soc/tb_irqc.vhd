library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_irqc is
    generic(
        N_RANDOM : natural  := 50000;
        SEED1    : positive := 11;
        SEED2    : positive := 59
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
        variable pend   : std_logic_vector(2 downto 0);
        variable exp_rd : std_logic_vector(31 downto 0);
        variable exp_irq : std_logic;
        variable errors, checks, n_irq, n_wen, n_wsoft : natural := 0;
        variable s1     : positive := SEED1;
        variable s2     : positive := SEED2;
        variable r      : real;
        variable v_rg   : natural;
        variable v_rs   : std_logic;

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

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 20 then
                report "@" & time'image(now) & " sel=" & std_logic'image(sel) & " we=" & std_logic'image(we)
                    & " reg=" & integer'image(to_integer(unsigned(reg))) & " be=" & to_string(be) & " wd=0x"
                    & to_hstring(wd) & " gpio_irq=" & std_logic'image(gpio_irq) & " rx_irq=" & std_logic'image(rx_irq)
                    & " rst=" & std_logic'image(rst) & " enable=" & to_string(m_en) & " soft=" & std_logic'image(m_soft)
                    & ": " & msg severity error;
            end if;
        end procedure;

        procedure check_out is
        begin
            pend := m_soft & rx_irq & gpio_irq;
            case to_integer(unsigned(reg)) is
                when 0      => exp_rd := (31 downto 3 => '0') & pend;
                when 1      => exp_rd := (31 downto 3 => '0') & m_en;
                when 2      => exp_rd := (31 downto 1 => '0') & m_soft;
                when others => exp_rd := (others => '0');
            end case;
            if (pend and m_en) /= "000" then exp_irq := '1'; else exp_irq := '0'; end if;
            checks := checks + 2;
            if rd /= exp_rd then
                fail("rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(exp_rd));
            end if;
            if irq /= exp_irq then
                fail("irq got=" & std_logic'image(irq) & " expected=" & std_logic'image(exp_irq));
            end if;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                      b : std_logic_vector(3 downto 0); g, x, rs : std_logic) is
        begin
            wait until falling_edge(clk);
            sel      <= s;
            we       <= w;
            reg      <= std_logic_vector(to_unsigned(rg, 6));
            wd       <= d;
            be       <= b;
            gpio_irq <= g;
            rx_irq   <= x;
            rst      <= rs;
            wait for 1 ns;
            check_out;
            if exp_irq = '1' then n_irq := n_irq + 1; end if;
            wait until rising_edge(clk);
            if rs = '1' then
                m_en := (others => '0');
                m_soft := '0';
            elsif s = '1' and w = '1' and b(0) = '1' then
                if rg = 1 then m_en := d(2 downto 0); n_wen := n_wen + 1; end if;
                if rg = 2 then m_soft := d(0); n_wsoft := n_wsoft + 1; end if;
            end if;
            wait for 1 ns;
            check_out;
        end procedure;
    begin
        cyc('0', '0', 0, x"00000000", "0000", '1', '1', '1');
        cyc('0', '0', 0, x"00000000", "0000", '1', '1', '1');
        cyc('0', '0', 0, x"00000000", "0000", '1', '1', '0');
        cyc('0', '0', 0, x"00000000", "0000", '0', '0', '0');

        for g in 0 to 1 loop
            for x in 0 to 1 loop
                for e in 0 to 7 loop
                    cyc('1', '1', 1, std_logic_vector(to_unsigned(e, 32)), "0001", '0', '0', '0');
                    cyc('0', '0', 0, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    cyc('0', '0', 1, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    cyc('1', '1', 2, x"00000001", "0001", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    cyc('0', '0', 0, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    cyc('0', '0', 2, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    cyc('1', '1', 2, x"00000000", "0001", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                    cyc('0', '0', 0, x"00000000", "0000", std_logic'val(2 + g), std_logic'val(2 + x), '0');
                end loop;
            end loop;
        end loop;

        cyc('1', '1', 1, x"00000007", "0001", '0', '0', '0');
        cyc('1', '1', 1, x"00000000", "1110", '1', '1', '0');
        cyc('1', '1', 2, x"00000001", "1110", '1', '1', '0');
        cyc('0', '1', 1, x"00000000", "0001", '1', '1', '0');
        cyc('1', '0', 1, x"00000000", "0001", '1', '1', '0');
        cyc('1', '1', 0, x"00000000", "0001", '1', '1', '0');
        cyc('1', '1', 3, x"00000000", "0001", '1', '1', '0');
        cyc('1', '1', 2, x"FFFFFFFE", "0001", '0', '0', '0');
        cyc('1', '1', 2, x"00000001", "0001", '0', '0', '0');
        cyc('1', '1', 1, x"FFFFFFF8", "1111", '1', '1', '0');
        cyc('1', '1', 1, x"00000004", "1111", '1', '1', '0');
        cyc('0', '0', 0, x"00000000", "0000", '1', '1', '0');
        for g in 3 to 63 loop
            cyc('1', '1', g, x"FFFFFFFF", "1111", '1', '1', '0');
            cyc('0', '0', g, x"00000000", "0000", '1', '1', '0');
        end loop;
        cyc('0', '0', 2, x"00000000", "0000", '0', '0', '1');
        cyc('0', '0', 1, x"00000000", "0000", '1', '1', '0');

        for n in 1 to N_RANDOM loop
            case rnd(8) is
                when 0 | 1  => v_rg := 0;
                when 2 | 3  => v_rg := 1;
                when 4 | 5  => v_rg := 2;
                when others => v_rg := rnd(64);
            end case;
            if rnd(300) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            cyc(rbit, rbit, v_rg, rnd_vec(32), rnd_vec(4), rbit, rbit, v_rs);
        end loop;

        report "tb_irqc: " & integer'image(checks) & " checks, " & integer'image(n_wen) & " ENABLE writes, "
            & integer'image(n_wsoft) & " SOFT writes, " & integer'image(n_irq) & " irq cycles, "
            & integer'image(errors) & " errors";
        assert errors = 0 report "tb_irqc FAILED" severity failure;
        report "tb_irqc PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;