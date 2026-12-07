library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_hex is
    generic(
        N_RANDOM : natural  := 30000;
        SEED1    : positive := 5;
        SEED2    : positive := 77
    );
end entity tb_hex;

architecture sim of tb_hex is
    constant T : time := 10 ns;

    signal clk  : std_logic := '0';
    signal rst  : std_logic := '1';
    signal sel  : std_logic := '0';
    signal we   : std_logic := '0';
    signal reg  : std_logic_vector(5 downto 0) := (others => '0');
    signal wd   : std_logic_vector(31 downto 0) := (others => '0');
    signal be   : std_logic_vector(3 downto 0) := (others => '0');
    signal rd   : std_logic_vector(31 downto 0);
    signal seg  : std_logic_vector(47 downto 0);
    signal done : boolean := false;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.hex
        port map(
            clk => clk,
            rst => rst,
            sel => sel,
            we  => we,
            reg => reg,
            wd  => wd,
            be  => be,
            rd  => rd,
            seg => seg
        );

    stim : process
        variable m      : std_logic_vector(47 downto 0) := (others => '0');
        variable exp_rd : std_logic_vector(31 downto 0);
        variable errors, checks, writes, partial : natural := 0;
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
                    & " reg=" & integer'image(to_integer(unsigned(reg))) & " be=" & to_string(be)
                    & " wd=0x" & to_hstring(wd) & " rst=" & std_logic'image(rst) & ": " & msg severity error;
            end if;
        end procedure;

        procedure check_out is
        begin
            case to_integer(unsigned(reg)) is
                when 0      => exp_rd := m(31 downto 0);
                when 1      => exp_rd := x"0000" & m(47 downto 32);
                when others => exp_rd := (others => '0');
            end case;
            checks := checks + 2;
            if rd /= exp_rd then
                fail("rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(exp_rd));
            end if;
            if seg /= m then
                fail("seg got=0x" & to_hstring(seg) & " expected=0x" & to_hstring(m));
            end if;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                      b : std_logic_vector(3 downto 0); rs : std_logic) is
        begin
            wait until falling_edge(clk);
            sel <= s;
            we  <= w;
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wd  <= d;
            be  <= b;
            rst <= rs;
            wait for 1 ns;
            check_out;
            wait until rising_edge(clk);
            if rs = '1' then
                m := (others => '0');
            elsif s = '1' and w = '1' then
                if rg = 0 or rg = 1 then
                    writes := writes + 1;
                    if b /= "1111" and b /= "0000" then
                        partial := partial + 1;
                    end if;
                end if;
                for k in 0 to 3 loop
                    if b(k) = '1' then
                        if rg = 0 then
                            m(8 * k + 7 downto 8 * k) := d(8 * k + 7 downto 8 * k);
                        elsif rg = 1 and k < 2 then
                            m(32 + 8 * k + 7 downto 32 + 8 * k) := d(8 * k + 7 downto 8 * k);
                        end if;
                    end if;
                end loop;
            end if;
            wait for 1 ns;
            check_out;
        end procedure;
    begin
        cyc('0', '0', 0, x"00000000", "0000", '1');
        cyc('0', '0', 0, x"00000000", "0000", '0');

        cyc('1', '1', 0, x"4F5B063F", "1111", '0');
        cyc('0', '0', 0, x"00000000", "0000", '0');
        cyc('1', '1', 1, x"FFFF7F06", "1111", '0');
        cyc('0', '0', 1, x"00000000", "0000", '0');
        for k in 0 to 3 loop
            cyc('1', '1', 0, x"A5A5A5A5", std_logic_vector(to_unsigned(2 ** k, 4)), '0');
            cyc('0', '0', 0, x"00000000", "0000", '0');
            cyc('1', '1', 1, x"C3C3C3C3", std_logic_vector(to_unsigned(2 ** k, 4)), '0');
            cyc('0', '0', 1, x"00000000", "0000", '0');
        end loop;
        cyc('0', '1', 0, x"FFFFFFFF", "1111", '0');
        cyc('1', '0', 0, x"FFFFFFFF", "1111", '0');
        cyc('1', '1', 0, x"FFFFFFFF", "0000", '0');
        for g in 2 to 63 loop
            cyc('1', '1', g, x"FFFFFFFF", "1111", '0');
            cyc('0', '0', g, x"00000000", "0000", '0');
        end loop;
        cyc('0', '0', 0, x"00000000", "0000", '0');
        cyc('0', '0', 1, x"00000000", "0000", '0');
        cyc('0', '0', 0, x"00000000", "0000", '1');

        for n in 1 to N_RANDOM loop
            case rnd(6) is
                when 0 | 1  => v_rg := 0;
                when 2 | 3  => v_rg := 1;
                when others => v_rg := rnd(64);
            end case;
            if rnd(200) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            cyc(rbit, rbit, v_rg, rnd_vec(32), rnd_vec(4), v_rs);
        end loop;

        report "tb_hex: " & integer'image(checks) & " checks, " & integer'image(writes) & " writes ("
            & integer'image(partial) & " partial be), " & integer'image(errors) & " errors";
        assert errors = 0 report "tb_hex FAILED" severity failure;
        report "tb_hex PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;