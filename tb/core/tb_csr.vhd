library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_csr is
    generic(
        N_RANDOM : natural  := 100000;
        SEED1    : positive := 7;
        SEED2    : positive := 31
    );
end entity tb_csr;

architecture sim of tb_csr is
    constant T : time := 10 ns;

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal we       : std_logic := '0';
    signal addr     : std_logic_vector(11 downto 0) := (others => '0');
    signal op       : std_logic_vector(1 downto 0) := "00";
    signal src      : std_logic_vector(31 downto 0) := (others => '0');
    signal irq      : std_logic := '0';
    signal mret     : std_logic := '0';
    signal mtip     : std_logic := '0';
    signal ecall    : std_logic := '0';
    signal pc       : std_logic_vector(31 downto 0) := (others => '0');
    signal rdata    : std_logic_vector(31 downto 0);
    signal mtvec    : std_logic_vector(31 downto 0);
    signal mepc     : std_logic_vector(31 downto 0);
    signal take_irq : std_logic;
    signal done     : boolean := false;

    subtype w32 is std_logic_vector(31 downto 0);
    subtype a12 is std_logic_vector(11 downto 0);
    constant A_MSTATUS : a12 := x"300";
    constant A_MIE     : a12 := x"304";
    constant A_MTVEC   : a12 := x"305";
    constant A_MEPC    : a12 := x"341";
    constant A_MCAUSE  : a12 := x"342";
    constant A_MIP     : a12 := x"344";
    constant RW : std_logic_vector(1 downto 0) := "01";
    constant RS : std_logic_vector(1 downto 0) := "10";
    constant RC : std_logic_vector(1 downto 0) := "11";
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.csr
        port map(
            clk      => clk,
            rst      => rst,
            we       => we,
            addr     => addr,
            op       => op,
            src      => src,
            irq      => irq,
            mret     => mret,
            mtip     => mtip,
            pc       => pc,
            ecall    => ecall,
            rdata    => rdata,
            mtvec    => mtvec,
            mepc     => mepc,
            take_irq => take_irq
        );

    stim : process
        variable s1     : positive := SEED1;
        variable s2     : positive := SEED2;
        variable r      : real;
        variable m_mie, m_mpie, m_meie, m_mtie : std_logic := '0';
        variable m_mtvec, m_mepc, m_mcause : w32 := (others => '0');
        variable errors, checks, cycles : natural := 0;
        variable n_ext, n_tim, n_both, n_mret, n_we, n_blocked : natural := 0;
        variable n_ecall, n_ecall_irq, n_ecall_mie0 : natural := 0;

        impure function rnd(n : positive) return natural is
        begin
            uniform(s1, s2, r);
            return integer(trunc(r * real(n))) mod n;
        end function;

        impure function rnd_word return std_logic_vector is
            variable w : w32;
        begin
            for i in 0 to 3 loop
                w(8 * i + 7 downto 8 * i) := std_logic_vector(to_unsigned(rnd(256), 8));
            end loop;
            return w;
        end function;

        impure function rnd_sl(n : positive) return std_logic is
        begin
            if rnd(n) = 0 then return '1'; else return '0'; end if;
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 30 then
                report "cycle " & integer'image(cycles) & " addr=0x" & to_hstring(addr) & " we=" & std_logic'image(we)
                    & " op=" & to_string(op) & " src=0x" & to_hstring(src) & " irq=" & std_logic'image(irq)
                    & " mtip=" & std_logic'image(mtip) & " mret=" & std_logic'image(mret) & " ecall=" & std_logic'image(ecall)
                    & " rst=" & std_logic'image(rst)
                    & ": " & msg severity error;
            end if;
        end procedure;

        procedure chk(ok : boolean; msg : string) is
        begin
            checks := checks + 1;
            if not ok then fail(msg); end if;
        end procedure;

        function rd_model(a : a12; mie, mpie, meie, mtie, i, t : std_logic; mtv, mep, mca : w32) return std_logic_vector is
            variable v : w32 := (others => '0');
        begin
            case a is
                when x"300" => v(3) := mie; v(7) := mpie;
                when x"304" => v(11) := meie; v(7) := mtie;
                when x"305" => v := mtv;
                when x"341" => v := mep;
                when x"342" => v := mca;
                when x"344" => v(11) := i; v(7) := t;
                when others => null;
            end case;
            return v;
        end function;

        procedure step(a : a12; w : std_logic; o : std_logic_vector(1 downto 0); s : w32;
                       i, t, mr : std_logic; p : w32; rs : std_logic; e : std_logic := '0') is
            variable old, nv : w32;
            variable ext, tim, ti : std_logic;
        begin
            addr <= a; we <= w; op <= o; src <= s; irq <= i; mtip <= t; mret <= mr; pc <= p; rst <= rs; ecall <= e;
            wait for 2 ns;
            cycles := cycles + 1;

            old := rd_model(a, m_mie, m_mpie, m_meie, m_mtie, i, t, m_mtvec, m_mepc, m_mcause);
            ext := i and m_meie;
            tim := t and m_mtie;
            ti := m_mie and (ext or tim);
            chk(rdata = old, "rdata got=0x" & to_hstring(rdata) & " expected=0x" & to_hstring(old));
            chk(take_irq = ti, "take_irq got=" & std_logic'image(take_irq) & " expected=" & std_logic'image(ti)
                & " (MIE=" & std_logic'image(m_mie) & " MEIE=" & std_logic'image(m_meie) & " MTIE=" & std_logic'image(m_mtie) & ")");
            chk(mtvec = m_mtvec, "mtvec got=0x" & to_hstring(mtvec) & " expected=0x" & to_hstring(m_mtvec));
            chk(mepc = m_mepc, "mepc got=0x" & to_hstring(mepc) & " expected=0x" & to_hstring(m_mepc));

            case o is
                when "01"   => nv := s;
                when "10"   => nv := old or s;
                when "11"   => nv := old and not s;
                when others => nv := old;
            end case;

            wait until rising_edge(clk);
            if rs = '1' then
                m_mie := '0'; m_mpie := '0'; m_meie := '0'; m_mtie := '0';
                m_mtvec := (others => '0'); m_mepc := (others => '0'); m_mcause := (others => '0');
            elsif ti = '1' then
                m_mepc := p(31 downto 2) & "00";
                if ext = '1' then
                    m_mcause := x"8000000B";
                    n_ext := n_ext + 1;
                    if tim = '1' then n_both := n_both + 1; end if;
                else
                    m_mcause := x"80000007";
                    n_tim := n_tim + 1;
                end if;
                m_mpie := m_mie;
                m_mie := '0';
                if e = '1' then n_ecall_irq := n_ecall_irq + 1; end if;
            elsif e = '1' then
                m_mepc := p(31 downto 2) & "00";
                m_mcause := x"0000000B";
                if m_mie = '0' then n_ecall_mie0 := n_ecall_mie0 + 1; end if;
                m_mpie := m_mie;
                m_mie := '0';
                n_ecall := n_ecall + 1;
            elsif mr = '1' then
                m_mie := m_mpie;
                m_mpie := '1';
                n_mret := n_mret + 1;
            elsif w = '1' then
                n_we := n_we + 1;
                case a is
                    when x"300" => m_mie := nv(3); m_mpie := nv(7);
                    when x"304" => m_meie := nv(11); m_mtie := nv(7);
                    when x"305" => m_mtvec := nv(31 downto 2) & "00";
                    when x"341" => m_mepc := nv(31 downto 2) & "00";
                    when x"342" => m_mcause := nv;
                    when others => null;
                end case;
            end if;
            if (i = '1' or t = '1') and ti = '0' then n_blocked := n_blocked + 1; end if;
            wait for 1 ns;
        end procedure;

        procedure csrw(a : a12; o : std_logic_vector(1 downto 0); s : w32) is
        begin
            step(a, '1', o, s, '0', '0', '0', x"00000000", '0');
        end procedure;

        procedure rd(a : a12; i : std_logic := '0'; t : std_logic := '0') is
        begin
            step(a, '0', "00", x"00000000", i, t, '0', x"00000000", '0');
        end procedure;

        procedure irqs(i, t : std_logic; p : w32) is
        begin
            step(A_MCAUSE, '0', "00", x"00000000", i, t, '0', p, '0');
        end procedure;

        procedure ecl(p : w32; i : std_logic := '0'; t : std_logic := '0'; mr : std_logic := '0';
                      w : std_logic := '0'; a : a12 := A_MCAUSE) is
        begin
            step(a, w, RW, x"FFFFFFFF", i, t, mr, p, '0', '1');
        end procedure;

        procedure ret is
        begin
            step(A_MSTATUS, '0', "00", x"00000000", '0', '0', '1', x"00000000", '0');
        end procedure;

        constant ADDRS : a12 := x"000";
        variable a : a12;
        variable o : std_logic_vector(1 downto 0);
    begin
        step(A_MSTATUS, '0', "00", x"00000000", '0', '0', '0', x"00000000", '1');
        step(A_MSTATUS, '0', "00", x"00000000", '0', '0', '0', x"00000000", '1');

        for k in 0 to 3 loop
            rd(A_MIP, std_logic(to_unsigned(k, 2)(0)), std_logic(to_unsigned(k, 2)(1)));
        end loop;
        irqs('1', '1', x"00000100");

        csrw(A_MTVEC, RW, x"00000103");
        rd(A_MTVEC);
        csrw(A_MEPC, RW, x"FFFFFFFF");
        rd(A_MEPC);
        csrw(A_MCAUSE, RW, x"DEADBEEF");
        rd(A_MCAUSE);
        csrw(A_MIE, RW, x"FFFFFFFF");
        rd(A_MIE);
        csrw(A_MIE, RC, x"00000800");
        rd(A_MIE);
        csrw(A_MIE, RC, x"00000080");
        csrw(A_MIE, RS, x"00000080");
        rd(A_MIE);
        csrw(A_MSTATUS, RS, x"00000008");
        rd(A_MSTATUS);

        irqs('1', '0', x"00000200");
        irqs('0', '1', x"00000300");
        rd(A_MCAUSE);
        rd(A_MEPC);
        rd(A_MSTATUS);
        ret;
        rd(A_MSTATUS);
        irqs('0', '1', x"00000403");
        rd(A_MCAUSE);
        ret;

        csrw(A_MIE, RW, x"00000800");
        irqs('0', '1', x"00000500");
        irqs('1', '0', x"00000600");
        rd(A_MCAUSE);
        ret;

        csrw(A_MIE, RW, x"00000880");
        irqs('1', '1', x"00000700");
        rd(A_MCAUSE);
        irqs('0', '1', x"00000704");
        ret;
        irqs('0', '1', x"00000708");
        rd(A_MCAUSE);
        ret;

        step(A_MIE, '1', RW, x"00000000", '1', '1', '1', x"00000800", '0');
        rd(A_MIE);
        step(A_MSTATUS, '1', RC, x"00000008", '0', '0', '1', x"00000900", '0');
        rd(A_MSTATUS);
        csrw(A_MSTATUS, RS, x"00000008");
        csrw(A_MIE, RS, x"00000880");
        step(A_MIE, '1', RW, x"00000000", '0', '1', '1', x"00000A00", '0');
        rd(A_MIE);
        rd(A_MCAUSE);

        csrw(A_MSTATUS, RW, x"00000000");
        csrw(A_MIE, RW, x"00000000");
        ecl(x"00001000");
        rd(A_MCAUSE);
        rd(A_MEPC);
        rd(A_MSTATUS);
        ret;
        rd(A_MSTATUS);
        csrw(A_MSTATUS, RW, x"00000008");
        ecl(x"00001104");
        rd(A_MCAUSE);
        rd(A_MSTATUS);
        ret;
        rd(A_MSTATUS);
        ecl(x"00001203");
        rd(A_MEPC);
        ret;
        csrw(A_MSTATUS, RW, x"00000008");
        csrw(A_MIE, RW, x"00000880");
        ecl(x"00001300", '1', '0');
        rd(A_MCAUSE);
        ret;
        ecl(x"00001400", '0', '1');
        rd(A_MCAUSE);
        ret;
        csrw(A_MSTATUS, RW, x"00000008");
        ecl(x"00001500", '0', '0', '1');
        rd(A_MSTATUS);
        rd(A_MCAUSE);
        ret;
        ecl(x"00001600", '0', '0', '0', '1', A_MEPC);
        rd(A_MEPC);
        rd(A_MCAUSE);
        ecl(x"00001700", '0', '0', '0', '1', A_MCAUSE);
        rd(A_MCAUSE);
        ecl(x"00001800", '0', '0', '0', '1', A_MSTATUS);
        rd(A_MSTATUS);
        ecl(x"00001900", '0', '0', '0', '1', A_MTVEC);
        rd(A_MTVEC);
        csrw(A_MIE, RW, x"00000000");
        csrw(A_MSTATUS, RW, x"00000000");
        ecl(x"00001A00", '1', '1');
        rd(A_MCAUSE);
        ecl(x"00001B00");
        ret;
        rd(A_MSTATUS);

        for k in 0 to 63 loop
            csrw(A_MSTATUS, RW, (31 downto 4 => '0') & std_logic(to_unsigned(k, 6)(0)) & "000");
            csrw(A_MIE, RW, (31 downto 12 => '0') & std_logic(to_unsigned(k, 6)(1)) & "000" & std_logic(to_unsigned(k, 6)(2)) & "0000000");
            irqs(std_logic(to_unsigned(k, 6)(3)), std_logic(to_unsigned(k, 6)(4)), std_logic_vector(to_unsigned(4 * k, 32)));
            rd(A_MCAUSE);
            if to_unsigned(k, 6)(5) = '1' then ret; end if;
        end loop;

        for n in 1 to N_RANDOM loop
            case rnd(10) is
                when 0 | 1 => a := A_MSTATUS;
                when 2 | 3 => a := A_MIE;
                when 4 => a := A_MTVEC;
                when 5 => a := A_MEPC;
                when 6 => a := A_MCAUSE;
                when 7 => a := A_MIP;
                when 8 => a := std_logic_vector(to_unsigned(16#300# + rnd(80), 12));
                when others => a := std_logic_vector(to_unsigned(rnd(4096), 12));
            end case;
            o := std_logic_vector(to_unsigned(rnd(4), 2));
            if rnd(3000) = 0 then
                step(a, '0', o, rnd_word, '0', '0', '0', rnd_word, '1');
            elsif rnd(20) = 0 then
                csrw(A_MSTATUS, RS, x"00000008");
            else
                step(a, rnd_sl(3), o, rnd_word, rnd_sl(4), rnd_sl(4), rnd_sl(10), rnd_word, '0', rnd_sl(12));
            end if;
        end loop;

        report "tb_csr: " & integer'image(cycles) & " cycles, " & integer'image(checks) & " checks, external traps "
            & integer'image(n_ext) & " (with timer pending " & integer'image(n_both) & "), timer traps " & integer'image(n_tim)
            & ", mret " & integer'image(n_mret) & ", writes " & integer'image(n_we) & ", masked requests "
            & integer'image(n_blocked) & ", ecall " & integer'image(n_ecall) & " (with MIE=0 " & integer'image(n_ecall_mie0)
            & ", under irq " & integer'image(n_ecall_irq) & "), " & integer'image(errors) & " errors";
        assert errors = 0 report "tb_csr FAILED" severity failure;
        report "tb_csr PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;