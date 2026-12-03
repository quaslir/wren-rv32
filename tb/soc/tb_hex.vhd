library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_hex is
    generic(
        N_RANDOM : natural  := 50000;
        SEED1    : positive := 3;
        SEED2    : positive := 77
    );
end entity tb_hex;

architecture sim of tb_hex is
    constant T : time := 10 ns;

    signal clk   : std_logic := '0';
    signal rst   : std_logic := '1';
    signal sel   : std_logic := '0';
    signal we    : std_logic := '0';
    signal reg   : std_logic_vector(5 downto 0) := (others => '0');
    signal wd    : std_logic_vector(31 downto 0) := (others => '0');
    signal be    : std_logic_vector(3 downto 0) := (others => '0');
    signal rd    : std_logic_vector(31 downto 0);
    signal hex   : std_logic_vector(23 downto 0);
    signal done  : boolean := false;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.hex
        port map(
            clk   => clk,
            rst   => rst,
            sel   => sel,
            we    => we,
            reg   => reg,
            wd    => wd,
            be    => be,
            rd    => rd,
            hex_out   => hex
        );

    stim : process
        variable m_hex  : std_logic_vector(23 downto 0) := (others => '0');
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
                    & to_hstring(wd) & " rst=" & std_logic'image(rst) & ": " & msg severity error;
            end if;
        end procedure;

        procedure check_out is
        begin
            case to_integer(unsigned(reg)) is
                when 0      => exp_rd := x"00" & m_hex;
                when others => exp_rd := (others => '0');
            end case;
            checks := checks + 2;
            if rd /= exp_rd then
                fail("rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(exp_rd));
            end if;
            if hex /= m_hex then
                fail("hex got=0x" & to_hstring(hex) & " expected=0x" & to_hstring(m_hex));
            end if;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                      b : std_logic_vector(3 downto 0); rs : std_logic) is
        begin
            wait until falling_edge(clk);
            sel   <= s;
            we    <= w;
            reg   <= std_logic_vector(to_unsigned(rg, 6));
            wd    <= d;
            be    <= b;
            rst   <= rs;
            wait for 1 ns;
            check_out;
            wait until rising_edge(clk);
            if rs = '1' then
                m_hex := (others => '0');
            elsif s = '1' and w = '1' and rg = 0 then
                writes := writes + 1;
                if b(0) = '1' then m_hex(7 downto 0) := d(7 downto 0); end if;
                if b(1) = '1' then m_hex(15 downto 8) := d(15 downto 8); end if;
                if b(2) = '1' then m_hex(23 downto 16) := d(23 downto 16); end if;
            end if;
            wait for 1 ns;
            check_out;
        end procedure;
    begin
        cyc('0', '0', 0, x"00000000", "0000", '1');
        cyc('0', '0', 0, x"00000000", "0000", '1');
        cyc('0', '0', 0, x"00000000", "0000", '0');
        cyc('0', '0', 1, x"00000000", "0000", '0');

        for b in 0 to 15 loop
            cyc('1', '1', 0, x"FFFFFFFF", "1111", '0');
            cyc('1', '1', 0, x"12345678", "0000", '0');
            cyc('1', '1', 0, x"00000000", std_logic_vector(to_unsigned(b, 4)), '0');
            cyc('0', '0', 0, x"00000000", "0000", '0');
        end loop;

        cyc('1', '1', 0, x"00ABCDEF", "1111", '0');
        cyc('0', '1', 0, x"00000000", "1111", '0');
        cyc('1', '0', 0, x"00000000", "1111", '0');
        cyc('1', '1', 1, x"00000000", "1111", '0');
        for g in 2 to 63 loop
            cyc('1', '1', g, x"00000000", "1111", '0');
        end loop;
        cyc('1', '1', 0, x"FF123456", "1111", '0');
        cyc('0', '0', 0, x"00000000", "0000", '1');

        for n in 1 to N_RANDOM loop
            case rnd(4) is
                when 0 | 3  => v_rg := 0;
                when 1      => v_rg := 1;
                when others => v_rg := rnd(64);
            end case;
            if rnd(200) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            cyc(rnd_vec(1)(0), rnd_vec(1)(0), v_rg, rnd_vec(32), rnd_vec(4), v_rs);
        end loop;

        report "tb_hex: " & integer'image(checks) & " checks, " & integer'image(writes) & " writes, "
            & integer'image(errors) & " errors";
        assert errors = 0 report "tb_hex FAILED" severity failure;
        report "tb_hex PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;