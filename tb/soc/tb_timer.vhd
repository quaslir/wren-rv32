library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_timer is
    generic(
        N_RANDOM : natural  := 50000;
        SEED1    : positive := 29;
        SEED2    : positive := 41
    );
end entity tb_timer;

architecture sim of tb_timer is
    constant T : time := 10 ns;

    signal clk  : std_logic := '0';
    signal rst  : std_logic := '1';
    signal sel  : std_logic := '0';
    signal we   : std_logic := '0';
    signal reg  : std_logic_vector(5 downto 0) := (others => '0');
    signal wd   : std_logic_vector(31 downto 0) := (others => '0');
    signal be   : std_logic_vector(3 downto 0) := (others => '0');
    signal rd   : std_logic_vector(31 downto 0);
    signal mtip : std_logic;
    signal done : boolean := false;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.timer
        port map(
            clk  => clk,
            rst  => rst,
            sel  => sel,
            we   => we,
            reg  => reg,
            wd   => wd,
            be   => be,
            rd   => rd,
            mtip => mtip
        );

    stim : process
        variable m_time  : unsigned(63 downto 0) := (others => '0');
        variable m_cmp   : unsigned(63 downto 0) := (others => '1');
        variable known   : boolean := false;
        variable errors  : natural := 0;
        variable checks  : natural := 0;
        variable n_tw, n_cw, n_tip, n_carry : natural := 0;
        variable s1      : positive := SEED1;
        variable s2      : positive := SEED2;
        variable r       : real;
        variable exp_rd  : std_logic_vector(31 downto 0);
        variable v_rg    : natural;
        variable v_rs    : std_logic;
        variable v_d     : std_logic_vector(31 downto 0);
        variable base    : unsigned(63 downto 0);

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

        function merge(old : unsigned(31 downto 0); d : std_logic_vector(31 downto 0);
                       b : std_logic_vector(3 downto 0)) return unsigned is
            variable x : unsigned(31 downto 0) := old;
        begin
            for i in 0 to 3 loop
                if b(i) = '1' then
                    x(8 * i + 7 downto 8 * i) := unsigned(d(8 * i + 7 downto 8 * i));
                end if;
            end loop;
            return x;
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 20 then
                report "@" & time'image(now) & " sel=" & std_logic'image(sel) & " we=" & std_logic'image(we)
                    & " reg=" & integer'image(to_integer(unsigned(reg))) & " be=" & to_string(be) & " wd=0x"
                    & to_hstring(wd) & " rst=" & std_logic'image(rst) & " (model mtime=0x" & to_hstring(m_time)
                    & " mtimecmp=0x" & to_hstring(m_cmp) & "): " & msg severity error;
            end if;
        end procedure;

        procedure check_out is
            variable exp_tip : std_logic;
        begin
            if not known then
                return;
            end if;
            case to_integer(unsigned(reg)) is
                when 0      => exp_rd := std_logic_vector(m_time(31 downto 0));
                when 1      => exp_rd := std_logic_vector(m_time(63 downto 32));
                when 2      => exp_rd := std_logic_vector(m_cmp(31 downto 0));
                when 3      => exp_rd := std_logic_vector(m_cmp(63 downto 32));
                when others => exp_rd := (others => '0');
            end case;
            if m_time >= m_cmp then exp_tip := '1'; else exp_tip := '0'; end if;
            checks := checks + 2;
            if rd /= exp_rd then
                fail("rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(exp_rd));
            end if;
            if mtip /= exp_tip then
                fail("mtip got=" & std_logic'image(mtip) & " expected=" & std_logic'image(exp_tip));
            end if;
        end procedure;

        procedure cyc(s, w : std_logic; rg : natural; d : std_logic_vector(31 downto 0);
                      b : std_logic_vector(3 downto 0); rs : std_logic) is
            variable wr : boolean;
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
            wr := s = '1' and w = '1';
            if rs = '1' then
                m_time := (others => '0');
                m_cmp := (others => '1');
                known := true;
            elsif known then
                if wr and rg = 0 then
                    m_time(31 downto 0) := merge(m_time(31 downto 0), d, b);
                    n_tw := n_tw + 1;
                elsif wr and rg = 1 then
                    m_time(63 downto 32) := merge(m_time(63 downto 32), d, b);
                    n_tw := n_tw + 1;
                else
                    if m_time(31 downto 0) = x"FFFFFFFF" then n_carry := n_carry + 1; end if;
                    m_time := m_time + 1;
                end if;
                if wr and rg = 2 then
                    m_cmp(31 downto 0) := merge(m_cmp(31 downto 0), d, b);
                    n_cw := n_cw + 1;
                elsif wr and rg = 3 then
                    m_cmp(63 downto 32) := merge(m_cmp(63 downto 32), d, b);
                    n_cw := n_cw + 1;
                end if;
            end if;
            wait for 1 ns;
            if m_time >= m_cmp then n_tip := n_tip + 1; end if;
            check_out;
        end procedure;

        procedure idle(n : natural) is
        begin
            for i in 1 to n loop
                cyc('0', '0', rnd(4), x"00000000", "0000", '0');
            end loop;
        end procedure;
    begin
        cyc('0', '0', 0, x"00000000", "0000", '1');
        cyc('0', '0', 2, x"00000000", "0000", '1');
        idle(5);
        cyc('0', '0', 3, x"00000000", "0000", '0');

        cyc('1', '1', 0, x"00001000", "1111", '0');
        cyc('1', '1', 1, x"00000005", "1111", '0');
        idle(3);
        cyc('0', '1', 0, x"DEADBEEF", "1111", '0');
        cyc('1', '0', 0, x"DEADBEEF", "1111", '0');
        cyc('1', '1', 0, x"DEADBEEF", "0000", '0');
        idle(2);

        cyc('1', '1', 0, x"FFFFFFF0", "1111", '0');
        idle(40);

        cyc('1', '1', 2, x"11223344", "1111", '0');
        cyc('1', '1', 3, x"0BADCAFE", "1111", '0');
        for b in 0 to 15 loop
            cyc('1', '1', 2, x"AABBCCDD", std_logic_vector(to_unsigned(b, 4)), '0');
            cyc('1', '1', 3, x"55667788", std_logic_vector(to_unsigned(b, 4)), '0');
            cyc('1', '1', 0, x"01020304", std_logic_vector(to_unsigned(b, 4)), '0');
            cyc('1', '1', 1, x"00000006", std_logic_vector(to_unsigned(b, 4)), '0');
            idle(1);
        end loop;
        for g in 4 to 63 loop
            cyc('1', '1', g, x"00000000", "1111", '0');
        end loop;

        cyc('1', '1', 0, x"00000000", "1111", '0');
        cyc('1', '1', 1, x"00000000", "1111", '0');
        cyc('1', '1', 2, x"FFFFFFFF", "1111", '0');
        cyc('1', '1', 3, x"00000000", "1111", '0');
        cyc('1', '1', 2, x"00000020", "1111", '0');
        idle(40);
        cyc('1', '1', 1, x"00000001", "1111", '0');
        cyc('1', '1', 3, x"00000001", "1111", '0');
        cyc('1', '1', 2, x"00000000", "1111", '0');
        idle(3);
        cyc('1', '1', 3, x"00000002", "1111", '0');
        idle(3);
        cyc('0', '0', 0, x"00000000", "0000", '1');
        idle(3);

        for n in 1 to N_RANDOM loop
            case rnd(8) is
                when 0 to 5 => v_rg := rnd(4);
                when others => v_rg := rnd(64);
            end case;
            if rnd(500) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            v_d := rnd_vec(32);
            if rnd(2) = 0 and (v_rg = 2 or v_rg = 3) then
                base := m_time + to_unsigned(rnd(60), 64) - 30;
                if v_rg = 2 then
                    v_d := std_logic_vector(base(31 downto 0));
                else
                    v_d := std_logic_vector(base(63 downto 32));
                end if;
            elsif rnd(2) = 0 and v_rg = 1 then
                v_d := std_logic_vector(m_cmp(63 downto 32));
            elsif rnd(3) = 0 and v_rg = 0 then
                v_d := x"FFFFFF" & rnd_vec(8);
            end if;
            if rnd(4) = 0 then
                cyc(rnd_vec(1)(0), rnd_vec(1)(0), v_rg, v_d, rnd_vec(4), v_rs);
            else
                cyc('0', '0', rnd(4), v_d, rnd_vec(4), v_rs);
            end if;
        end loop;

        report "tb_timer: " & integer'image(checks) & " checks, mtime writes " & integer'image(n_tw)
            & ", mtimecmp writes " & integer'image(n_cw) & ", carries " & integer'image(n_carry)
            & ", cycles with mtip=1 " & integer'image(n_tip) & ", " & integer'image(errors) & " errors";
        assert errors = 0 report "tb_timer FAILED" severity failure;
        report "tb_timer PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;