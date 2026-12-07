library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_mmio is
    generic(
        N_RANDOM : natural  := 120000;
        SEED1    : positive := 41;
        SEED2    : positive := 43;
        CLK_HZ   : positive := 1_000_000;
        BAUD     : positive := 125_000;
        MIN_COV  : positive := 10;
        SWEEP_EVERY : positive := 4;
        MAX_ERR  : positive := 20
    );
end entity tb_mmio;

architecture sim of tb_mmio is
    constant T : time := 10 ns;
    constant DIV_RESET : natural := (CLK_HZ + BAUD / 2) / BAUD;

    subtype word is std_logic_vector(31 downto 0);
    constant ZERO : word := (others => '0');

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal we       : std_logic := '0';
    signal re       : std_logic := '0';
    signal addr     : word := x"80000000";
    signal wd       : word := ZERO;
    signal be       : std_logic_vector(3 downto 0) := "0000";
    signal gpio_in  : word := ZERO;
    signal uart_rx  : std_logic := '1';
    signal rd       : word;
    signal gpio_out : word;
    signal gpio_oe  : word;
    signal irq      : std_logic;
    signal mtip     : std_logic;
    signal uart_tx  : std_logic;
    signal hex_seg  : std_logic_vector(47 downto 0);
    signal done     : boolean := false;

    type cov_id is (
        RD_GPIO, RD_UART, RD_TIMER, RD_IRQC, WR_GPIO, WR_UART, WR_TIMER, WR_IRQC,
        WR_OOW_ALIAS, RD_OOW_ALIAS, WR_UNUSED_DEV, RD_UNUSED_DEV, WR_UNUSED_OFF, RD_UNUSED_OFF, ADDR31_LOW,
        RX_FRAME, RX_FERR, RX_OVR, RX_CONSUME, RX_CONSUME_SAME_EDGE, RXDATA_NO_RE, RE_OTHER_REG, RE_OTHER_DEV, RE_OOW,
        RX_PENDING_BIT, RX_IRQ, RX_IRQ_CLEARED_BY_READ, GPIO_IRQ, SOFT_IRQ, ALL3_PENDING, ALL3_IRQ,
        GPIO_EV_AND_CLR, GPIO_PARTIAL_BE, TX_FRAME, TX_WRITE_BUSY, DIV_WRITE, MTIP_RISE, TIMER_PARTIAL_BE,
        RST_MID, RST_RX_FRAME, RST_TX_BUSY
    );
    type cov_t is array (cov_id) of natural;

    function lanes(b : std_logic_vector(3 downto 0)) return word is
        variable m : word;
    begin
        for k in 0 to 3 loop
            m(8 * k + 7 downto 8 * k) := (others => b(k));
        end loop;
        return m;
    end function;

    function io(dev, off : natural) return word is
    begin
        return x"80000" & std_logic_vector(to_unsigned(dev, 4)) & std_logic_vector(to_unsigned(off, 8));
    end function;

    type rx_t is record
        valid, ovr, ferr : std_logic;
        data             : std_logic_vector(7 downto 0);
    end record;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.mmio
        generic map(
            CLK_HZ => CLK_HZ,
            BAUD   => BAUD
        )
        port map(
            clk      => clk,
            rst      => rst,
            we       => we,
            re       => re,
            addr     => addr,
            wd       => wd,
            be       => be,
            gpio_in  => gpio_in,
            uart_rx  => uart_rx,
            uart_tx  => uart_tx,
            rd       => rd,
            gpio_out => gpio_out,
            gpio_oe  => gpio_oe,
            irq      => irq,
            mtip     => mtip,
            hex_seg  => hex_seg
        );

    stim : process
        variable s1 : positive := SEED1;
        variable s2 : positive := SEED2;
        variable r  : real;
        variable cov : cov_t := (others => 0);
        variable errors, checks, cycles : natural := 0;

        variable g_odr, g_dir, g_imr, g_rtsr, g_ftsr, g_pr, g_prev : word := ZERO;
        variable h_seg : std_logic_vector(47 downto 0) := (others => '0');
        variable q_en : std_logic_vector(2 downto 0) := "000";
        variable q_soft : std_logic := '0';
        variable t_time : unsigned(63 downto 0) := (others => '0');
        variable t_cmp  : unsigned(63 downto 0) := (others => '1');
        variable u_div  : natural := DIV_RESET;
        variable rx     : rx_t := ('0', '0', '0', x"00");
        variable tx_busy_n : natural := 0;
        variable tx_bits  : std_logic_vector(9 downto 0) := (others => '1');
        variable tx_div    : natural := DIV_RESET;

        variable snd_active : boolean := false;
        variable snd_bits   : std_logic_vector(9 downto 0);
        variable snd_idx, snd_cnt, snd_start : natural := 0;
        variable snd_gap    : natural := 20;
        variable arr_due    : boolean := false;
        variable arr_lo, arr_hi : natural := 0;
        variable arr_byte   : std_logic_vector(7 downto 0);
        variable arr_good   : boolean := true;
        variable arr_maybe  : boolean := false;
        variable force_send : boolean := false;
        variable quiet_hold : natural := 0;
        variable cur_in     : word := ZERO;
        variable last_mtip  : std_logic := '0';
        variable last_rxirq : std_logic := '0';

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
            for i in 0 to rnd(3) loop
                v(rnd(32)) := '1';
            end loop;
            return v;
        end function;

        impure function g_irq return std_logic is
        begin
            if (g_pr and g_imr) /= ZERO then return '1'; end if;
            return '0';
        end function;

        impure function pend(v : std_logic) return std_logic_vector is
        begin
            return q_soft & v & g_irq;
        end function;

        impure function m_irq(v : std_logic) return std_logic is
        begin
            if (pend(v) and q_en) /= "000" then return '1'; end if;
            return '0';
        end function;

        impure function m_mtip return std_logic is
        begin
            if t_time >= t_cmp then return '1'; end if;
            return '0';
        end function;

        impure function m_tx return std_logic is
            variable k : natural;
        begin
            if tx_busy_n = 0 then return '1'; end if;
            k := (10 * tx_div - tx_busy_n) / tx_div;
            return tx_bits(k);
        end function;

        function in_window(a : word) return boolean is
        begin
            return unsigned(a(30 downto 12)) = 0;
        end function;

        function dev_of(a : word) return integer is
        begin
            if not in_window(a) then return -1; end if;
            return to_integer(unsigned(a(11 downto 8)));
        end function;

        impure function model_rd(a : word; pin : word; x : rx_t) return word is
            variable rg : natural := to_integer(unsigned(a(7 downto 2)));
            variable busy : std_logic := '0';
        begin
            if tx_busy_n > 0 then busy := '1'; end if;
            case dev_of(a) is
                when 0 =>
                    case rg is
                        when 0 => return pin;
                        when 1 => return g_odr;
                        when 2 => return g_dir;
                        when 6 => return g_imr;
                        when 7 => return g_rtsr;
                        when 8 => return g_ftsr;
                        when 9 => return g_pr;
                        when others => return ZERO;
                    end case;
                when 1 =>
                    case rg is
                        when 0 => return h_seg(31 downto 0);
                        when 1 => return x"0000" & h_seg(47 downto 32);
                        when others => return ZERO;
                    end case;
                when 2 =>
                    case rg is
                        when 1 => return (31 downto 4 => '0') & x.ferr & x.ovr & x.valid & busy;
                        when 2 => return x"000000" & x.data;
                        when 3 => return std_logic_vector(to_unsigned(u_div, 32));
                        when others => return ZERO;
                    end case;
                when 3 =>
                    case rg is
                        when 0 => return std_logic_vector(t_time(31 downto 0));
                        when 1 => return std_logic_vector(t_time(63 downto 32));
                        when 2 => return std_logic_vector(t_cmp(31 downto 0));
                        when 3 => return std_logic_vector(t_cmp(63 downto 32));
                        when others => return ZERO;
                    end case;
                when 4 =>
                    case rg is
                        when 0 => return (31 downto 3 => '0') & pend(x.valid);
                        when 1 => return (31 downto 3 => '0') & q_en;
                        when 2 => return (31 downto 1 => '0') & q_soft;
                        when others => return ZERO;
                    end case;
                when others => return ZERO;
            end case;
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= MAX_ERR then
                report "ERROR cycle " & integer'image(cycles) & " @" & time'image(now) & " rst=" & std_logic'image(rst)
                    & " we=" & std_logic'image(we) & " re=" & std_logic'image(re) & " addr=0x" & to_hstring(addr)
                    & " be=" & to_string(be) & " wd=0x" & to_hstring(wd) & " in=0x" & to_hstring(gpio_in)
                    & " rx_line=" & std_logic'image(uart_rx) & " | rx valid/ovr/ferr=" & std_logic'image(rx.valid)
                    & std_logic'image(rx.ovr) & std_logic'image(rx.ferr) & " en=" & to_string(q_en)
                    & " soft=" & std_logic'image(q_soft) & ": " & msg severity warning;
            end if;
        end procedure;

        procedure check_ports(tag : string) is
        begin
            checks := checks + 6;
            if hex_seg /= h_seg then fail(tag & " hex_seg got=0x" & to_hstring(hex_seg) & " expected=0x" & to_hstring(h_seg)); end if;
            if irq /= m_irq(rx.valid) then fail(tag & " irq got=" & std_logic'image(irq) & " expected=" & std_logic'image(m_irq(rx.valid))); end if;
            if mtip /= m_mtip then fail(tag & " mtip got=" & std_logic'image(mtip) & " expected=" & std_logic'image(m_mtip)); end if;
            if gpio_out /= g_odr then fail(tag & " gpio_out got=0x" & to_hstring(gpio_out) & " expected=0x" & to_hstring(g_odr)); end if;
            if gpio_oe /= g_dir then fail(tag & " gpio_oe got=0x" & to_hstring(gpio_oe) & " expected=0x" & to_hstring(g_dir)); end if;
            if uart_tx /= m_tx then fail(tag & " uart_tx got=" & std_logic'image(uart_tx) & " expected=" & std_logic'image(m_tx)); end if;
        end procedure;

        procedure check_rd(tag : string) is
            variable e : word;
        begin
            e := model_rd(addr, gpio_in, rx);
            checks := checks + 1;
            if rd /= e then
                fail(tag & " rd(0x" & to_hstring(addr) & ") got=0x" & to_hstring(rd) & " expected=0x" & to_hstring(e));
            end if;
        end procedure;

        type off_arr_t is array (natural range <>) of natural;
        constant SWEEP_A : off_arr_t := (16#000#, 16#004#, 16#008#, 16#00C#, 16#010#, 16#014#, 16#018#, 16#01C#, 16#020#, 16#024#,
                                         16#028#, 16#100#, 16#204#, 16#208#, 16#20C#, 16#200#, 16#210#, 16#300#, 16#304#, 16#308#,
                                         16#30C#, 16#310#, 16#400#, 16#404#, 16#408#, 16#40C#, 16#500#, 16#F04#);

        procedure sweep is
            variable save : word := addr;
            variable sre  : std_logic := re;
            variable swe  : std_logic := we;
        begin
            re <= '0';
            we <= '0';
            for i in SWEEP_A'range loop
                addr <= x"80000" & std_logic_vector(to_unsigned(SWEEP_A(i), 12));
                wait for 20 ps;
                check_rd("sweep");
            end loop;
            addr <= x"80001004";
            wait for 20 ps;
            check_rd("sweep");
            addr <= x"C0000208";
            wait for 20 ps;
            check_rd("sweep");
            addr <= save;
            re <= sre;
            we <= swe;
            wait for 20 ps;
        end procedure;

        procedure rx_snapshot(st, dt, pd : out word; ir : out std_logic) is
            variable save : word := addr;
            variable sre  : std_logic := re;
            variable swe  : std_logic := we;
        begin
            re <= '0';
            we <= '0';
            addr <= io(2, 16#04#); wait for 20 ps; st := rd;
            addr <= io(2, 16#08#); wait for 20 ps; dt := rd;
            addr <= io(4, 16#00#); wait for 20 ps; pd := rd;
            ir := irq;
            addr <= save;
            re <= sre;
            we <= swe;
            wait for 20 ps;
        end procedure;

        function rx_eq(x : rx_t; st, dt : word) return boolean is
        begin
            return st(3 downto 1) = x.ferr & x.ovr & x.valid and dt(7 downto 0) = x.data;
        end function;

        procedure cyc(w, rdx : std_logic; a, d : word; b : std_logic_vector(3 downto 0); pin : word; rs : std_logic) is
            variable dv      : integer;
            variable rg      : natural;
            variable m, clr, ev : word;
            variable wr      : boolean;
            variable consume : boolean;
            variable p_rx, n_rx, a_rx : rx_t;
            variable st, dt, pd : word;
            variable ir      : std_logic;
            variable o_mtip  : std_logic;
            variable t_wr    : boolean;
        begin
            wait until falling_edge(clk);
            we <= w; re <= rdx; addr <= a; wd <= d; be <= b; gpio_in <= pin; rst <= rs;
            if snd_active then
                uart_rx <= snd_bits(snd_idx);
            else
                uart_rx <= '1';
            end if;
            wait for 1 ns;
            check_rd("pre");
            check_ports("pre");
            if cycles mod SWEEP_EVERY = 0 or cycles < 20000 then
                sweep;
            end if;

            dv := dev_of(a);
            rg := to_integer(unsigned(a(7 downto 2)));
            m := lanes(b);
            wr := w = '1' and dv >= 0;
            consume := dv = 2 and rg = 2 and rdx = '1';
            p_rx := rx;
            o_mtip := m_mtip;

            if a(31) = '0' then cov(ADDR31_LOW) := cov(ADDR31_LOW) + 1; end if;
            if w = '1' then
                case dv is
                    when -1 =>
                        if unsigned(a(11 downto 8)) = 0 or (unsigned(a(11 downto 8)) >= 2 and unsigned(a(11 downto 8)) <= 4) then
                            cov(WR_OOW_ALIAS) := cov(WR_OOW_ALIAS) + 1;
                        end if;
                    when 0 => cov(WR_GPIO) := cov(WR_GPIO) + 1;
                    when 2 => cov(WR_UART) := cov(WR_UART) + 1;
                    when 3 => cov(WR_TIMER) := cov(WR_TIMER) + 1;
                    when 4 => cov(WR_IRQC) := cov(WR_IRQC) + 1;
                    when 1 => null;
                    when others => cov(WR_UNUSED_DEV) := cov(WR_UNUSED_DEV) + 1;
                end case;
                if (dv = 0 and rg > 9) or (dv = 2 and rg > 3) or (dv = 3 and rg > 3) or (dv = 4 and rg > 2) then
                    cov(WR_UNUSED_OFF) := cov(WR_UNUSED_OFF) + 1;
                end if;
            end if;
            if rdx = '1' then
                case dv is
                    when -1 =>
                        cov(RD_OOW_ALIAS) := cov(RD_OOW_ALIAS) + 1;
                        if a(11 downto 2) = "0010000010" and rx.valid = '1' then cov(RE_OOW) := cov(RE_OOW) + 1; end if;
                    when 0 => cov(RD_GPIO) := cov(RD_GPIO) + 1;
                    when 2 =>
                        cov(RD_UART) := cov(RD_UART) + 1;
                        if rg /= 2 and rx.valid = '1' then cov(RE_OTHER_REG) := cov(RE_OTHER_REG) + 1; end if;
                    when 3 => cov(RD_TIMER) := cov(RD_TIMER) + 1;
                    when 4 => cov(RD_IRQC) := cov(RD_IRQC) + 1;
                    when others => cov(RD_UNUSED_DEV) := cov(RD_UNUSED_DEV) + 1;
                end case;
                if dv /= 2 and dv >= 0 and a(7 downto 2) = "000010" and rx.valid = '1' then cov(RE_OTHER_DEV) := cov(RE_OTHER_DEV) + 1; end if;
                if (dv = 0 and rg > 9) or (dv = 2 and rg > 3) or (dv = 3 and rg > 3) or (dv = 4 and rg > 2) then
                    cov(RD_UNUSED_OFF) := cov(RD_UNUSED_OFF) + 1;
                end if;
            end if;
            if dv = 2 and rg = 2 and rdx = '0' and rx.valid = '1' then cov(RXDATA_NO_RE) := cov(RXDATA_NO_RE) + 1; end if;
            if pend(rx.valid) = "111" then
                cov(ALL3_PENDING) := cov(ALL3_PENDING) + 1;
                if q_en = "111" then cov(ALL3_IRQ) := cov(ALL3_IRQ) + 1; end if;
            end if;
            if rx.valid = '1' then cov(RX_PENDING_BIT) := cov(RX_PENDING_BIT) + 1; end if;
            if (pend(rx.valid) and q_en) = "010" then cov(RX_IRQ) := cov(RX_IRQ) + 1; end if;
            if (pend(rx.valid) and q_en) = "001" then cov(GPIO_IRQ) := cov(GPIO_IRQ) + 1; end if;
            if (pend(rx.valid) and q_en) = "100" then cov(SOFT_IRQ) := cov(SOFT_IRQ) + 1; end if;

            ev := (pin and not g_prev and g_rtsr) or (not pin and g_prev and g_ftsr);

            if rs = '1' then
                if (g_odr or g_dir or g_imr or g_pr) /= ZERO or q_en /= "000" or rx.valid = '1' then cov(RST_MID) := cov(RST_MID) + 1; end if;
                if snd_active then cov(RST_RX_FRAME) := cov(RST_RX_FRAME) + 1; end if;
                if tx_busy_n > 0 then cov(RST_TX_BUSY) := cov(RST_TX_BUSY) + 1; end if;
                g_odr := ZERO; g_dir := ZERO; g_imr := ZERO; g_rtsr := ZERO; g_ftsr := ZERO; g_pr := ZERO;
                h_seg := (others => '0');
                q_en := "000"; q_soft := '0';
                t_time := (others => '0'); t_cmp := (others => '1');
                u_div := DIV_RESET;
                rx := ('0', '0', '0', x"00");
                tx_busy_n := 0;
                snd_active := false;
                arr_due := false;
                snd_gap := 12 * DIV_RESET;
                quiet_hold := 0;
            else
                if dv = 0 and wr then
                    if b /= "0000" and b /= "1111" then cov(GPIO_PARTIAL_BE) := cov(GPIO_PARTIAL_BE) + 1; end if;
                    case rg is
                        when 1 => g_odr := (g_odr and not m) or (d and m);
                        when 2 => g_dir := (g_dir and not m) or (d and m);
                        when 4 => g_odr := g_odr or (d and m);
                        when 5 => g_odr := g_odr and not (d and m);
                        when 6 => g_imr := (g_imr and not m) or (d and m);
                        when 7 => g_rtsr := (g_rtsr and not m) or (d and m);
                        when 8 => g_ftsr := (g_ftsr and not m) or (d and m);
                        when others => null;
                    end case;
                end if;
                if dv = 0 and wr and rg = 9 then
                    clr := d and m;
                    if (clr and ev) /= ZERO then cov(GPIO_EV_AND_CLR) := cov(GPIO_EV_AND_CLR) + 1; end if;
                    g_pr := (g_pr and not clr) or ev;
                else
                    g_pr := g_pr or ev;
                end if;

                if dv = 1 and wr and rg = 0 then
                    h_seg(31 downto 0) := (h_seg(31 downto 0) and not m) or (d and m);
                elsif dv = 1 and wr and rg = 1 then
                    h_seg(47 downto 32) := (h_seg(47 downto 32) and not m(15 downto 0)) or (d(15 downto 0) and m(15 downto 0));
                end if;

                if dv = 4 and wr and b(0) = '1' then
                    if rg = 1 then q_en := d(2 downto 0); end if;
                    if rg = 2 then q_soft := d(0); end if;
                end if;

                t_wr := dv = 3 and wr and (rg = 0 or rg = 1);
                if t_wr then
                    if b /= "0000" and b /= "1111" then cov(TIMER_PARTIAL_BE) := cov(TIMER_PARTIAL_BE) + 1; end if;
                    if rg = 0 then
                        t_time(31 downto 0) := unsigned((std_logic_vector(t_time(31 downto 0)) and not m) or (d and m));
                    else
                        t_time(63 downto 32) := unsigned((std_logic_vector(t_time(63 downto 32)) and not m) or (d and m));
                    end if;
                else
                    t_time := t_time + 1;
                end if;
                if dv = 3 and wr and rg = 2 then
                    t_cmp(31 downto 0) := unsigned((std_logic_vector(t_cmp(31 downto 0)) and not m) or (d and m));
                elsif dv = 3 and wr and rg = 3 then
                    t_cmp(63 downto 32) := unsigned((std_logic_vector(t_cmp(63 downto 32)) and not m) or (d and m));
                end if;

                if dv = 2 and wr and rg = 3 then
                    cov(DIV_WRITE) := cov(DIV_WRITE) + 1;
                    if b(0) = '1' then u_div := (u_div / 256) * 256 + to_integer(unsigned(d(7 downto 0))); end if;
                    if b(1) = '1' then u_div := (u_div mod 256) + 256 * to_integer(unsigned(d(15 downto 8))); end if;
                end if;
                if tx_busy_n > 0 then
                    tx_busy_n := tx_busy_n - 1;
                    if dv = 2 and wr and rg = 0 and b(0) = '1' then cov(TX_WRITE_BUSY) := cov(TX_WRITE_BUSY) + 1; end if;
                elsif dv = 2 and wr and rg = 0 and b(0) = '1' then
                    cov(TX_FRAME) := cov(TX_FRAME) + 1;
                    tx_bits := '1' & d(7 downto 0) & '0';
                    tx_div := u_div;
                    tx_busy_n := 10 * u_div;
                end if;

                n_rx := rx;
                if consume then
                    n_rx.valid := '0'; n_rx.ovr := '0'; n_rx.ferr := '0';
                    if rx.valid = '1' then cov(RX_CONSUME) := cov(RX_CONSUME) + 1; end if;
                end if;
                rx := n_rx;
            end if;
            g_prev := pin;

            wait until rising_edge(clk);
            cycles := cycles + 1;
            wait for 1 ns;

            if rs = '0' and arr_due and cycles >= arr_lo then
                a_rx := n_rx;
                if arr_good then
                    if p_rx.valid = '1' and not consume then
                        a_rx.ovr := '1';
                    else
                        a_rx.data := arr_byte;
                        a_rx.valid := '1';
                    end if;
                else
                    a_rx.ferr := '1';
                end if;
                rx_snapshot(st, dt, pd, ir);
                if a_rx /= n_rx then
                    if rx_eq(a_rx, st, dt) then
                        rx := a_rx;
                        arr_due := false;
                        if arr_good and p_rx.valid = '1' and not consume then cov(RX_OVR) := cov(RX_OVR) + 1;
                        elsif arr_good then cov(RX_FRAME) := cov(RX_FRAME) + 1;
                        else cov(RX_FERR) := cov(RX_FERR) + 1;
                        end if;
                        if arr_good and consume and p_rx.valid = '1' then cov(RX_CONSUME_SAME_EDGE) := cov(RX_CONSUME_SAME_EDGE) + 1; end if;
                    elsif rx_eq(n_rx, st, dt) then
                        if cycles >= arr_hi and arr_maybe then
                            arr_due := false;
                        elsif cycles >= arr_hi then
                            fail("UART frame 0x" & to_hstring(arr_byte) & " good_stop=" & boolean'image(arr_good)
                                 & " sent at cycle " & integer'image(snd_start) & " not received by cycle " & integer'image(arr_hi));
                            arr_due := false;
                        end if;
                    else
                        fail("UART RX state STATUS=0x" & to_hstring(st) & " RXDATA=0x" & to_hstring(dt)
                             & " matches neither arrival nor no-arrival of frame 0x" & to_hstring(arr_byte));
                        arr_due := false;
                    end if;
                else
                    arr_maybe := true;
                    if cycles >= arr_hi then
                        arr_due := false;
                    end if;
                end if;
            end if;

            if rs = '0' then
                if m_mtip = '1' and o_mtip = '0' then cov(MTIP_RISE) := cov(MTIP_RISE) + 1; end if;
                if last_rxirq = '1' and m_irq(rx.valid) = '0' and consume and (pend(p_rx.valid) and q_en) = "010" then
                    cov(RX_IRQ_CLEARED_BY_READ) := cov(RX_IRQ_CLEARED_BY_READ) + 1;
                end if;
            end if;
            last_rxirq := m_irq(rx.valid);

            check_rd("post");
            check_ports("post");

            if rs = '0' then
                if snd_active then
                    snd_cnt := snd_cnt + 1;
                    if snd_cnt = u_div then
                        snd_cnt := 0;
                        if snd_idx = 9 then
                            snd_active := false;
                            if snd_bits(9) = '0' then snd_gap := 2 * u_div + rnd(3 * u_div); else snd_gap := rnd(4 * u_div); end if;
                        else
                            snd_idx := snd_idx + 1;
                        end if;
                    end if;
                elsif snd_gap > 0 then
                    snd_gap := snd_gap - 1;
                elsif not arr_due and quiet_hold = 0 and (force_send or rnd(4) = 0) then
                    force_send := false;
                    snd_active := true;
                    arr_byte := rnd_vec(8);
                    arr_good := rnd(8) /= 0;
                    if arr_good then snd_bits := '1' & arr_byte & '0'; else snd_bits := '0' & arr_byte & '0'; end if;
                    snd_idx := 0;
                    snd_cnt := 0;
                    snd_start := cycles;
                    arr_due := true;
                    arr_maybe := false;
                    arr_lo := cycles + 9 * u_div;
                    arr_hi := cycles + 10 * u_div + 8;
                end if;
                if quiet_hold > 0 then quiet_hold := quiet_hold - 1; end if;
            end if;
        end procedure;

        impure function quiet return boolean is
        begin
            return not snd_active and not arr_due and tx_busy_n = 0;
        end function;

        procedure bus_wr(a, d : word; b : std_logic_vector(3 downto 0)) is
        begin
            cyc('1', '0', a, d, b, cur_in, '0');
        end procedure;

        procedure bus_rd(a : word) is
        begin
            cyc('0', '1', a, ZERO, "0000", cur_in, '0');
        end procedure;

        procedure idle(n : natural) is
        begin
            for i in 1 to n loop
                cyc('0', '0', x"80000F00", ZERO, "0000", cur_in, '0');
            end loop;
        end procedure;

        procedure wait_rx(lim : natural) is
        begin
            for i in 1 to lim loop
                exit when rx.valid = '1' and not snd_active and not arr_due;
                idle(1);
            end loop;
        end procedure;

        procedure send_and_wait is
        begin
            force_send := true;
            snd_gap := 0;
            idle(2);
            while snd_active or arr_due loop
                idle(1);
            end loop;
        end procedure;

        variable v_a, v_d : word;
        variable v_b : std_logic_vector(3 downto 0);
        variable v_w, v_r, v_rs : std_logic;
        variable dsel, rg : natural;
    begin
        cyc('0', '0', x"80000000", ZERO, "0000", ZERO, '1');
        cyc('0', '0', x"80000000", ZERO, "0000", ZERO, '1');
        idle(3);

        for dv in 0 to 15 loop
            for off in 0 to 63 loop
                if dv = 2 and off = 3 then
                    bus_wr(io(dv, 4 * off), std_logic_vector(to_unsigned(u_div, 32)), "1111");
                    bus_rd(io(dv, 4 * off));
                else
                    bus_wr(io(dv, 4 * off), x"FFFFFFFF", "1111");
                    bus_rd(io(dv, 4 * off));
                    bus_wr(io(dv, 4 * off), ZERO, "1111");
                end if;
            end loop;
            cyc('0', '0', x"80000000", ZERO, "0000", ZERO, '1');
        end loop;
        for bit in 12 to 30 loop
            v_a := io(0, 4);
            v_a(bit) := '1';
            bus_wr(v_a, x"FFFFFFFF", "1111");
            v_a := io(4, 4);
            v_a(bit) := '1';
            bus_wr(v_a, x"FFFFFFFF", "1111");
            v_a := io(3, 8);
            v_a(bit) := '1';
            bus_wr(v_a, ZERO, "1111");
            v_a := io(2, 8);
            v_a(bit) := '1';
            bus_rd(v_a);
        end loop;
        for dv in 0 to 4 loop
            bus_wr(x"0000" & "0000" & std_logic_vector(to_unsigned(dv, 4)) & x"04", x"0000FFFF", "1111");
        end loop;

        bus_wr(io(4, 16#04#), x"00000002", "0001");
        idle(3);
        snd_gap := 0;
        wait_rx(40 * DIV_RESET);
        for i in 1 to 3 loop
            bus_rd(io(2, 16#08#) or x"00000003");
            bus_wr(io(2, 16#08#), ZERO, "1111");
            bus_rd(io(0, 16#08#));
            bus_rd(io(2, 16#04#));
            bus_rd(io(3, 16#08#));
            v_a := io(2, 16#08#);
            v_a(20) := '1';
            bus_rd(v_a);
        end loop;
        cyc('0', '1', io(2, 16#08#), ZERO, "0000", cur_in, '0');
        idle(2);

        bus_wr(io(0, 16#20#), x"00100000", "1111");
        bus_wr(io(0, 16#18#), x"00100000", "1111");
        bus_wr(io(4, 16#04#), x"00000007", "0001");
        bus_wr(io(4, 16#08#), x"00000001", "0001");
        cur_in := x"00100000";
        idle(2);
        cur_in := ZERO;
        idle(1);
        snd_gap := 0;
        wait_rx(40 * DIV_RESET);
        idle(3);
        bus_wr(io(4, 16#08#), ZERO, "0001");
        bus_wr(io(0, 16#24#), x"00100000", "1111");
        bus_rd(io(2, 16#08#));
        idle(2);

        bus_wr(io(2, 16#00#), x"000000A5", "0001");
        bus_wr(io(2, 16#00#), x"0000005A", "0001");
        idle(12 * DIV_RESET);
        bus_wr(io(3, 16#08#), x"00000100", "1111");
        bus_wr(io(3, 16#0C#), ZERO, "1111");
        idle(300);

        for round in 1 to 6 loop
            for k in 0 to DIV_RESET + 8 loop
                if rx.valid = '1' then bus_rd(io(2, 16#08#)); end if;
                send_and_wait;
                force_send := true;
                snd_gap := 0;
                idle(2);
                while cycles + 1 < arr_lo + k and arr_due loop
                    idle(1);
                end loop;
                bus_rd(io(2, 16#08#));
                while snd_active or arr_due loop
                    idle(1);
                end loop;
                bus_rd(io(2, 16#08#));
            end loop;
        end loop;

        for n in 1 to N_RANDOM loop
            case rnd(8) is
                when 0 | 1 | 2 => cur_in := cur_in;
                when 3 | 4     => cur_in := cur_in xor sparse;
                when 5         => cur_in := not cur_in;
                when others    => cur_in := cur_in;
            end case;
            dsel := rnd(20);
            case dsel is
                when 0 to 4   => v_a := io(0, 4 * (rnd(16)));
                when 5        => v_a := io(1, 4 * (rnd(4)));
                when 6 to 10  => v_a := io(2, 4 * (rnd(5)));
                when 11 to 12 => v_a := io(3, 4 * (rnd(5)));
                when 13 to 16 => v_a := io(4, 4 * (rnd(4)));
                when 17       => v_a := io(rnd(16), 4 * rnd(64));
                when others   =>
                    v_a := io(rnd(5), 4 * rnd(10));
                    v_a(12 + rnd(19)) := '1';
            end case;
            v_a(1 downto 0) := rnd_vec(2);
            if rnd(10) = 0 then v_a(31) := '0'; end if;
            rg := to_integer(unsigned(v_a(7 downto 2)));
            v_w := '0';
            v_r := '0';
            if rnd(3) = 0 then v_w := '1'; end if;
            if rnd(3) = 0 then v_r := '1'; end if;
            case rnd(5) is
                when 0      => v_d := rnd_vec(32);
                when 1      => v_d := sparse;
                when 2      => v_d := x"FFFFFFFF";
                when 3      => v_d := g_pr;
                when others => v_d := rnd_vec(32) and rnd_vec(32);
            end case;
            if rnd(3) = 0 then v_b := rnd_vec(4); else v_b := "1111"; end if;
            if dev_of(v_a) = 2 and rg = 3 and v_w = '1' then
                if quiet and rnd(4) = 0 then
                    v_d := x"0000000" & std_logic_vector(to_unsigned(4 + rnd(12), 4));
                    quiet_hold := 4;
                else
                    v_w := '0';
                end if;
            end if;
            if dev_of(v_a) = 3 and v_w = '1' and rnd(2) = 0 then
                v_d := std_logic_vector(t_time(31 downto 0) + to_unsigned(rnd(400), 32));
                if rg = 1 or rg = 3 then v_d := std_logic_vector(t_time(63 downto 32)); end if;
            end if;
            if rnd(3000) = 0 then v_rs := '1'; else v_rs := '0'; end if;
            cyc(v_w, v_r, v_a, v_d, v_b, cur_in, v_rs);
        end loop;

        for k in cov_id loop
            report "tb_mmio coverage " & cov_id'image(k) & " = " & integer'image(cov(k));
            if k = RX_CONSUME_SAME_EDGE then rg := minimum(MIN_COV, 3); else rg := MIN_COV; end if;
            if cov(k) < rg then
                fail("coverage " & cov_id'image(k) & " = " & integer'image(cov(k)) & " < " & integer'image(rg));
            end if;
        end loop;
        report "tb_mmio: " & integer'image(cycles) & " cycles, " & integer'image(checks) & " checks, "
            & integer'image(errors) & " errors";
        assert errors = 0 report "tb_mmio FAILED" severity failure;
        report "tb_mmio PASSED";
        done <= true;
        std.env.finish;
    end process;
end architecture sim;
