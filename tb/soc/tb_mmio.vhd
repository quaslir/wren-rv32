library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_mmio is
    generic(
        N_RANDOM : natural  := 200000;
        SEED1    : positive := 41;
        SEED2    : positive := 43
    );
end entity tb_mmio;

architecture sim of tb_mmio is
    constant T : time := 10 ns;

    signal clk   : std_logic := '0';
    signal rst   : std_logic := '1';
    signal we    : std_logic := '0';
    signal re    : std_logic := '0';
    signal addr  : std_logic_vector(31 downto 0) := x"80000000";
    signal wd    : std_logic_vector(31 downto 0) := (others => '0');
    signal be    : std_logic_vector(3 downto 0) := "0000";
    signal gpio_in : std_logic_vector(31 downto 0) := (others => '0');
    signal btn   : std_logic := '0';
    signal rd    : std_logic_vector(31 downto 0);
    signal gpio_out : std_logic_vector(31 downto 0);
    signal gpio_oe  : std_logic_vector(31 downto 0);
    signal irq   : std_logic;
    signal mtip  : std_logic;
    signal uart_tx : std_logic;
    signal done  : boolean := false;

    constant A_IDR   : natural := 16#000#;
    constant A_ODR   : natural := 16#004#;
    constant A_DIR   : natural := 16#008#;
    constant A_SET   : natural := 16#010#;
    constant A_CLR   : natural := 16#014#;
    constant A_MT_LO : natural := 16#300#;
    constant A_MT_HI : natural := 16#304#;
    constant A_MC_LO : natural := 16#308#;
    constant A_MC_HI : natural := 16#30C#;
    constant A_IRQ   : natural := 16#400#;
    type off_arr_t is array (natural range <>) of natural;
    constant GOOD : off_arr_t := (A_IDR, A_ODR, A_DIR, A_SET, A_CLR, A_MT_LO, A_MT_HI, A_MC_LO, A_MC_HI, A_IRQ);
    constant BAD  : off_arr_t := (16#00C#, 16#018#, 16#0FC#, 16#100#, 16#104#, 16#1F0#, 16#210#, 16#2FC#, 16#310#, 16#3FC#,
                                  16#404#, 16#500#, 16#800#, 16#C08#, 16#F0C#, 16#FFC#);

    function io(off : natural) return std_logic_vector is
    begin
        return x"80000" & std_logic_vector(to_unsigned(off, 12));
    end function;

    function merge(old, nw : std_logic_vector(31 downto 0); b : std_logic_vector(3 downto 0)) return std_logic_vector is
        variable r : std_logic_vector(31 downto 0) := old;
    begin
        for i in 0 to 3 loop
            if b(i) = '1' then
                r(8 * i + 7 downto 8 * i) := nw(8 * i + 7 downto 8 * i);
            end if;
        end loop;
        return r;
    end function;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.mmio
        port map(
            clk   => clk,
            rst   => rst,
            we    => we,
            re    => re,
            addr  => addr,
            wd    => wd,
            be    => be,
            gpio_in => gpio_in,
            btn   => btn,
            rd    => rd,
            gpio_out => gpio_out,
            gpio_oe  => gpio_oe,
            irq   => irq,
            mtip  => mtip,
            uart_rx => '1',
            uart_tx => uart_tx
        );

    stim : process
        variable s1      : positive := SEED1;
        variable s2      : positive := SEED2;
        variable r       : real;
        variable m_odr   : std_logic_vector(31 downto 0) := (others => '0');
        variable m_dir   : std_logic_vector(31 downto 0) := (others => '0');
        variable m_flag  : std_logic := '0';
        variable m_prev  : std_logic := '0';
        variable m_time  : unsigned(63 downto 0) := (others => '0');
        variable m_cmp   : unsigned(63 downto 0) := (others => '1');
        variable errors, checks, cycles : natural := 0;
        variable n_tw, n_cw, n_tr, n_mtip, n_rise, n_hold : natural := 0;

        impure function rnd(n : positive) return natural is
        begin
            uniform(s1, s2, r);
            return integer(trunc(r * real(n))) mod n;
        end function;

        impure function rnd_word return std_logic_vector is
            variable w : std_logic_vector(31 downto 0);
        begin
            for i in 0 to 3 loop
                w(8 * i + 7 downto 8 * i) := std_logic_vector(to_unsigned(rnd(256), 8));
            end loop;
            return w;
        end function;

        impure function rnd_good return natural is
        begin
            return GOOD(rnd(GOOD'length));
        end function;

        impure function rnd_any return natural is
        begin
            if rnd(3) = 0 then
                return BAD(rnd(BAD'length));
            end if;
            return GOOD(rnd(GOOD'length));
        end function;

        impure function rnd_be return std_logic_vector is
        begin
            case rnd(8) is
                when 0 => return "0001";
                when 1 => return "0010";
                when 2 => return "0100";
                when 3 => return "1000";
                when 4 => return "0011";
                when 5 => return "1100";
                when 6 => return std_logic_vector(to_unsigned(rnd(16), 4));
                when others => return "1111";
            end case;
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 30 then
                report "cycle " & integer'image(cycles) & " addr=0x" & to_hstring(addr) & " we=" & std_logic'image(we)
                    & " be=" & to_string(be) & " wd=0x" & to_hstring(wd) & " rst=" & std_logic'image(rst) & ": " & msg
                    severity error;
            end if;
        end procedure;

        procedure chk(ok : boolean; msg : string) is
        begin
            checks := checks + 1;
            if not ok then
                fail(msg);
            end if;
        end procedure;

        function hx(u : unsigned) return string is
        begin
            return to_hstring(std_logic_vector(u));
        end function;

        procedure ucyc(a : std_logic_vector(31 downto 0); w : std_logic; d : std_logic_vector(31 downto 0);
                       b : std_logic_vector(3 downto 0)) is
        begin
            addr <= a;
            we   <= w;
            wd   <= d;
            be   <= b;
            rst  <= '0';
            wait until rising_edge(clk);
            wait for 1 ns;
            we <= '0';
            be <= "0000";
            wait for 1 ns;
        end procedure;

        procedure uchk(ok : boolean; msg : string) is
        begin
            checks := checks + 1;
            if not ok then
                errors := errors + 1;
                report "UART via mmio: " & msg severity error;
            end if;
        end procedure;

        procedure step(a : std_logic_vector(31 downto 0); w : std_logic; b : std_logic_vector(3 downto 0);
                       d : std_logic_vector(31 downto 0); s : std_logic_vector(31 downto 0); bt, rs : std_logic) is
            variable off      : natural;
            variable inw      : boolean;
            variable exp_rd   : std_logic_vector(31 downto 0);
            variable rise     : std_logic;
            variable set, clr : boolean;
            variable lo, hi   : std_logic_vector(31 downto 0);
            variable mt_write : boolean;
        begin
            addr  <= a;
            we    <= w;
            be    <= b;
            wd    <= d;
            gpio_in <= s;
            btn   <= bt;
            rst   <= rs;
            wait for 2 ns;
            cycles := cycles + 1;

            inw := unsigned(a(30 downto 12)) = 0;
            off := to_integer(unsigned(a(11 downto 0))) / 4 * 4;
            exp_rd := (others => '0');
            if inw then
                case off is
                    when A_IDR   => exp_rd := s;
                    when A_ODR   => exp_rd := m_odr;
                    when A_DIR   => exp_rd := m_dir;
                    when A_IRQ   => exp_rd(0) := m_flag;
                    when A_MT_LO => exp_rd := std_logic_vector(m_time(31 downto 0)); n_tr := n_tr + 1;
                    when A_MT_HI => exp_rd := std_logic_vector(m_time(63 downto 32)); n_tr := n_tr + 1;
                    when A_MC_LO => exp_rd := std_logic_vector(m_cmp(31 downto 0));
                    when A_MC_HI => exp_rd := std_logic_vector(m_cmp(63 downto 32));
                    when others  => null;
                end case;
            end if;
            chk(rd = exp_rd, "rd got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(exp_rd));
            chk(gpio_out = m_odr, "gpio_out got=0x" & to_hstring(gpio_out) & " expected=0x" & to_hstring(m_odr));
            chk(gpio_oe = m_dir, "gpio_oe got=0x" & to_hstring(gpio_oe) & " expected=0x" & to_hstring(m_dir));
            chk(irq = m_flag, "irq got=" & std_logic'image(irq) & " expected=" & std_logic'image(m_flag));
            if m_time >= m_cmp then
                n_mtip := n_mtip + 1;
                chk(mtip = '1', "mtip got=" & std_logic'image(mtip) & " expected '1' (mtime=0x" & hx(m_time) & " mtimecmp=0x" & hx(m_cmp) & ")");
            else
                chk(mtip = '0', "mtip got=" & std_logic'image(mtip) & " expected '0' (mtime=0x" & hx(m_time) & " mtimecmp=0x" & hx(m_cmp) & ")");
            end if;

            wait until rising_edge(clk);
            rise := bt and not m_prev;
            m_prev := bt;
            if rise = '1' then n_rise := n_rise + 1; end if;
            if rs = '1' then
                m_odr := (others => '0');
                m_dir := (others => '0');
                m_flag := '0';
                m_time := (others => '0');
                m_cmp := (others => '1');
            else
                mt_write := w = '1' and inw and (off = A_MT_LO or off = A_MT_HI);
                if not mt_write then
                    m_time := m_time + 1;
                end if;
                set := rise = '1';
                clr := false;
                if w = '1' and inw then
                    case off is
                        when A_ODR =>
                            m_odr := merge(m_odr, d, b);
                        when A_DIR =>
                            m_dir := merge(m_dir, d, b);
                        when A_SET =>
                            m_odr := merge(m_odr, m_odr or d, b);
                        when A_CLR =>
                            m_odr := merge(m_odr, m_odr and not d, b);
                        when A_IRQ =>
                            if b(0) = '1' and d(1) = '1' then set := true; end if;
                            if b(0) = '1' and d(0) = '1' then clr := true; end if;
                        when A_MT_LO =>
                            lo := merge(std_logic_vector(m_time(31 downto 0)), d, b);
                            m_time(31 downto 0) := unsigned(lo);
                            n_tw := n_tw + 1;
                        when A_MT_HI =>
                            hi := merge(std_logic_vector(m_time(63 downto 32)), d, b);
                            m_time(63 downto 32) := unsigned(hi);
                            n_tw := n_tw + 1;
                        when A_MC_LO =>
                            m_cmp(31 downto 0) := unsigned(merge(std_logic_vector(m_cmp(31 downto 0)), d, b));
                            n_cw := n_cw + 1;
                        when A_MC_HI =>
                            m_cmp(63 downto 32) := unsigned(merge(std_logic_vector(m_cmp(63 downto 32)), d, b));
                            n_cw := n_cw + 1;
                        when others => null;
                    end case;
                end if;
                if set then
                    m_flag := '1';
                elsif clr then
                    m_flag := '0';
                end if;
            end if;
            wait for 1 ns;
        end procedure;

        procedure idle(n : natural) is
        begin
            for i in 1 to n loop
                step(io(A_IDR), '0', "0000", x"00000000", x"00000000", btn, '0');
            end loop;
        end procedure;

        procedure wr(off : natural; d : std_logic_vector(31 downto 0); b : std_logic_vector(3 downto 0) := "1111") is
        begin
            step(io(off), '1', b, d, x"00000000", btn, '0');
        end procedure;

        procedure rdc(off : natural) is
        begin
            step(io(off), '0', "0000", rnd_word, rnd_word, btn, '0');
        end procedure;

        variable a  : std_logic_vector(31 downto 0);
        variable k  : natural;
        variable bt : std_logic := '0';
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        step(io(A_IDR), '0', "0000", x"00000000", x"00000000", '0', '1');
        step(io(A_IDR), '0', "0000", x"00000000", x"00000000", '0', '1');

        for i in 1 to 5 loop rdc(A_MT_LO); end loop;
        rdc(A_MT_HI); rdc(A_MC_LO); rdc(A_MC_HI);
        idle(10);
        for off in 0 to 7 loop
            wr(off * 4, x"A5A5A5A5");
            rdc(off * 4);
        end loop;

        wr(A_MC_HI, x"FFFFFFFF");
        wr(A_MC_LO, x"FFFFFFFF");
        wr(A_MT_HI, x"00000000");
        wr(A_MT_LO, x"FFFFFFF0");
        for i in 1 to 24 loop rdc(A_MT_LO); rdc(A_MT_HI); end loop;
        wr(A_MT_HI, x"00000001");
        wr(A_MT_LO, x"00000000");
        wr(A_MC_LO, x"00000020");
        wr(A_MC_HI, x"00000001");
        idle(40);
        wr(A_MC_HI, x"FFFFFFFF");
        wr(A_MC_LO, x"00000000");
        wr(A_MC_HI, x"00000002");
        idle(5);
        wr(A_MT_HI, x"00000002");
        wr(A_MT_LO, x"FFFFFFFF", "0001");
        idle(3);
        wr(A_MT_LO, x"12345678", "0100");
        wr(A_MT_LO, x"12345678", "1000");
        wr(A_MT_HI, x"89ABCDEF", "0010");
        wr(A_MT_LO, x"00000000", "0000");
        wr(A_MC_HI, x"80000000");
        wr(A_MT_HI, x"7FFFFFFF");
        wr(A_MT_LO, x"FFFFFFF8");
        idle(20);
        wr(A_MT_LO, x"000000FF", "0001");
        for i in 1 to 8 loop wr(A_ODR, rnd_word, rnd_be); rdc(A_ODR); end loop;
        for i in 1 to 8 loop wr(A_DIR, rnd_word, rnd_be); rdc(A_DIR); end loop;
        for i in 1 to 8 loop wr(A_SET, rnd_word, rnd_be); rdc(A_ODR); end loop;
        for i in 1 to 8 loop wr(A_CLR, rnd_word, rnd_be); rdc(A_ODR); end loop;
        for i in 1 to 4 loop rdc(A_IDR); rdc(A_SET); rdc(A_CLR); end loop;
        for i in 1 to 8 loop wr(A_MC_LO, rnd_word, rnd_be); end loop;
        for i in BAD'range loop wr(BAD(i), rnd_word, "1111"); rdc(BAD(i)); end loop;

        for n in 1 to N_RANDOM loop
            k := rnd(100);
            if k < 50 then
                case rnd(10) is
                    when 0 | 1 => a := io(A_MT_LO);
                    when 2 => a := io(A_MT_HI);
                    when 3 | 4 => a := io(A_MC_LO);
                    when 5 => a := io(A_MC_HI);
                    when others => a := io(rnd_good);
                end case;
            elsif k < 60 then
                a := io(rnd_any + rnd(4));
            elsif k < 70 then
                a := rnd_word;
            else
                a := io(rnd_any);
                a(31) := std_logic(to_unsigned(rnd(2), 1)(0));
            end if;
            if rnd(20) = 0 then bt := not bt; end if;
            if rnd(3000) = 0 then
                step(a, '0', "0000", rnd_word, rnd_word, bt, '1');
            else
                step(a, std_logic(to_unsigned(rnd(2), 1)(0)), rnd_be, rnd_word,
                     rnd_word, bt, '0');
            end if;
            if rnd(500) = 0 then
                wr(A_MT_HI, rnd_word);
                wr(A_MC_HI, std_logic_vector(m_time(63 downto 32)));
                wr(A_MC_LO, std_logic_vector(m_time(31 downto 0) + 10 + rnd(30)));
                n_hold := n_hold + 1;
            end if;
        end loop;

        rst <= '1'; we <= '0'; be <= "0000";
        wait until rising_edge(clk); wait for 1 ns;
        rst <= '0';
        ucyc(io(16#20C#), '0', x"00000000", "0000");
        uchk(rd = x"0000015B", "UART DIV after reset must read 0x0000015B (347 = 40 MHz / 115200) at 0x8000020C");
        uchk(uart_tx = '1', "uart_tx must be 1 after reset");
        ucyc(io(16#204#), '0', x"00000000", "0000");
        uchk(rd = x"00000000", "UART STATUS after reset must read 0 at 0x80000204");
        ucyc(io(16#20C#), '1', x"00000004", "0011");
        ucyc(io(16#20C#), '0', x"00000000", "0000");
        uchk(rd = x"00000004", "UART DIV write through mmio at 0x8000020C");
        ucyc(x"80001200", '1', x"00000055", "1111");
        uchk(uart_tx = '1', "write to 0x80001200 (outside the I/O window) must not start the UART");
        ucyc(io(16#300#) or x"00000200", '1', x"00000055", "1111");
        uchk(uart_tx = '1', "write to 0x80000300 must not start the UART");
        ucyc(io(16#400#), '1', x"00000055", "1111");
        uchk(uart_tx = '1', "write to IRQC must not start the UART");
        ucyc(io(16#200#), '1', x"000000A6", "0001");
        uchk(uart_tx = '0', "write to TXDATA 0x80000200 must start the frame (start bit)");
        ucyc(io(16#204#), '0', x"00000000", "0000");
        uchk(rd = x"00000001", "UART STATUS must read TX_BUSY=1 during the frame");
        for i in 1 to 3 loop ucyc(io(16#000#), '0', x"00000000", "0000"); end loop;
        uchk(uart_tx = '0', "uart_tx 4 cycles after TXDATA write (DIV=4) must be bit 0 of 0xA6 = 0");
        for i in 1 to 4 loop ucyc(io(16#000#), '0', x"00000000", "0000"); end loop;
        uchk(uart_tx = '1', "uart_tx 8 cycles after TXDATA write (DIV=4) must be bit 1 of 0xA6 = 1");
        for i in 1 to 40 loop ucyc(io(16#000#), '0', x"00000000", "0000"); end loop;
        ucyc(io(16#204#), '0', x"00000000", "0000");
        uchk(rd = x"00000000", "UART STATUS must read 0 after the frame");
        uchk(uart_tx = '1', "uart_tx must be 1 after the frame");

        report "tb_mmio: " & integer'image(cycles) & " cycles, " & integer'image(checks) & " checks, mtime writes "
            & integer'image(n_tw) & ", mtimecmp writes " & integer'image(n_cw) & ", mtime reads " & integer'image(n_tr)
            & ", cycles with mtip=1 " & integer'image(n_mtip) & ", button edges " & integer'image(n_rise)
            & ", compare setups " & integer'image(n_hold) & ", " & integer'image(errors) & " errors";
        assert errors = 0 report "tb_mmio FAILED" severity failure;
        report "tb_mmio PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;