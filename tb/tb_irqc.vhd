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

    signal clk  : std_logic := '0';
    signal rst  : std_logic := '1';
    signal sel  : std_logic := '0';
    signal we   : std_logic := '0';
    signal reg  : std_logic_vector(5 downto 0) := (others => '0');
    signal wd   : std_logic_vector(31 downto 0) := (others => '0');
    signal be   : std_logic_vector(3 downto 0) := (others => '0');
    signal btn  : std_logic := '0';
    signal rd   : std_logic_vector(31 downto 0);
    signal irq  : std_logic;
    signal done : boolean := false;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.irqc
        port map(
            clk => clk,
            rst => rst,
            sel => sel,
            we  => we,
            reg => reg,
            wd  => wd,
            be  => be,
            btn => btn,
            rd  => rd,
            irq => irq
        );

    stim : process
        variable m_flag : std_logic := '0';
        variable m_prev : std_logic := '0';
        variable errors : natural := 0;
        variable checks : natural := 0;
        variable n_set, n_clr, n_btn, n_both : natural := 0;
        variable s1     : positive := SEED1;
        variable s2     : positive := SEED2;
        variable r      : real;
        variable exp_rd : std_logic_vector(31 downto 0);
        variable v_rg   : natural;
        variable v_rs   : std_logic;
        variable v_d    : std_logic_vector(31 downto 0);
        variable v_bt   : std_logic;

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
                    & to_hstring(wd) & " btn=" & std_logic'image(btn) & " rst=" & std_logic'image(rst) & ": " & msg
                    severity error;
            end if;
        end procedure;

        procedure check_out is
        begin
            if to_integer(unsigned(reg)) = 0 then
                exp_rd := (31 downto 1 => '0') & m_flag;
            else
                exp_rd := (others => '0');
            end if;
            checks := checks + 2;
            if rd /= exp_rd then
                fail("rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(exp_rd));
            end if;
            if irq /= m_flag then
                fail("irq got=" & std_logic'image(irq) & " expected=" & std_logic'image(m_flag));
            end if;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                      b : std_logic_vector(3 downto 0); bt : std_logic; rs : std_logic) is
            variable wr, set_v, clr_v : boolean;
        begin
            wait until falling_edge(clk);
            sel <= s;
            we  <= w;
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wd  <= d;
            be  <= b;
            btn <= bt;
            rst <= rs;
            wait for 1 ns;
            check_out;
            wait until rising_edge(clk);
            wr := s = '1' and w = '1' and rg = 0 and b(0) = '1';
            set_v := (bt = '1' and m_prev = '0') or (wr and d(1) = '1');
            clr_v := wr and d(0) = '1';
            if rs = '1' then
                m_flag := '0';
            elsif set_v then
                m_flag := '1';
                n_set := n_set + 1;
                if bt = '1' and m_prev = '0' then n_btn := n_btn + 1; end if;
                if clr_v then n_both := n_both + 1; end if;
            elsif clr_v then
                m_flag := '0';
                n_clr := n_clr + 1;
            end if;
            m_prev := bt;
            wait for 1 ns;
            check_out;
        end procedure;
    begin
        cyc('0', '0', 0, x"00000000", "0000", '0', '1');
        cyc('0', '0', 0, x"00000000", "0000", '0', '1');
        cyc('0', '0', 0, x"00000000", "0000", '0', '0');

        cyc('1', '1', 0, x"00000002", "0001", '0', '0');
        cyc('0', '0', 0, x"00000000", "0000", '0', '0');
        cyc('1', '1', 0, x"00000001", "0001", '0', '0');
        cyc('0', '0', 0, x"00000000", "0000", '0', '0');
        cyc('1', '1', 0, x"00000003", "0001", '0', '0');
        cyc('1', '1', 0, x"00000001", "0001", '0', '0');

        cyc('1', '1', 0, x"00000002", "1110", '0', '0');
        cyc('0', '1', 0, x"00000002", "0001", '0', '0');
        cyc('1', '0', 0, x"00000002", "0001", '0', '0');
        for g in 1 to 63 loop
            cyc('1', '1', g, x"00000002", "1111", '0', '0');
        end loop;

        cyc('0', '0', 0, x"00000000", "0000", '1', '0');
        cyc('1', '1', 0, x"00000001", "0001", '1', '0');
        cyc('0', '0', 0, x"00000000", "0000", '1', '0');
        cyc('0', '0', 0, x"00000000", "0000", '0', '0');
        cyc('1', '1', 0, x"00000001", "0001", '1', '0');
        cyc('1', '1', 0, x"00000001", "0001", '0', '0');

        cyc('0', '0', 0, x"00000000", "0000", '1', '1');
        cyc('0', '0', 0, x"00000000", "0000", '1', '0');
        cyc('0', '0', 0, x"00000000", "0000", '0', '1');
        cyc('0', '0', 0, x"00000000", "0000", '1', '0');
        cyc('1', '1', 0, x"00000001", "0001", '1', '0');

        for n in 1 to N_RANDOM loop
            case rnd(4) is
                when 0 | 1 | 3 => v_rg := 0;
                when others    => v_rg := rnd(64);
            end case;
            if rnd(300) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            v_d := rnd_vec(32);
            if rnd(3) = 0 then v_bt := not btn; else v_bt := btn; end if;
            cyc(rnd_vec(1)(0), rnd_vec(1)(0), v_rg, v_d, rnd_vec(4), v_bt, v_rs);
        end loop;

        report "tb_irqc: " & integer'image(checks) & " checks, set " & integer'image(n_set) & " (button "
            & integer'image(n_btn) & ", set+clear same cycle " & integer'image(n_both) & "), clear "
            & integer'image(n_clr) & ", " & integer'image(errors) & " errors";
        assert errors = 0 report "tb_irqc FAILED" severity failure;
        report "tb_irqc PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;