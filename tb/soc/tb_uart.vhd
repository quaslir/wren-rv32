library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_uart is
    generic(
        CLK_HZ   : positive := 40_000_000;
        BAUD     : positive := 115_200;
        N_RANDOM : natural  := 40;
        SEED1    : positive := 17;
        SEED2    : positive := 59
    );
end entity tb_uart;

architecture sim of tb_uart is
    constant T    : time := 10 ns;
    constant DIV0 : natural := (CLK_HZ + BAUD / 2) / BAUD;
    constant DIV0_V : std_logic_vector(31 downto 0) := std_logic_vector(to_unsigned(DIV0, 32));

    signal clk    : std_logic := '0';
    signal rst    : std_logic := '1';
    signal sel    : std_logic := '0';
    signal we     : std_logic := '0';
    signal re     : std_logic := '0';
    signal reg    : std_logic_vector(5 downto 0) := (others => '0');
    signal wd     : std_logic_vector(31 downto 0) := (others => '0');
    signal be     : std_logic_vector(3 downto 0) := (others => '0');
    signal rx     : std_logic := '1';
    signal rd     : std_logic_vector(31 downto 0);
    signal tx     : std_logic;
    signal rx_irq : std_logic;
    signal done   : boolean := false;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.uart
        generic map(
            CLK_HZ => CLK_HZ,
            BAUD   => BAUD
        )
        port map(
            clk    => clk,
            rst    => rst,
            sel    => sel,
            we     => we,
            re     => re,
            reg    => reg,
            wd     => wd,
            be     => be,
            rx     => rx,
            rd     => rd,
            tx     => tx,
            rx_irq => rx_irq
        );

    stim : process
        variable errors : natural := 0;
        variable checks : natural := 0;
        variable s1     : positive := SEED1;
        variable s2     : positive := SEED2;
        variable r      : real;
        variable v      : std_logic_vector(31 downto 0);
        variable cur_div : natural := DIV0;
        variable inj    : integer;
        variable bt     : std_logic_vector(7 downto 0);
        variable bt2    : std_logic_vector(7 downto 0);
        variable got    : std_logic_vector(31 downto 0);
        variable irq0   : boolean := true;
        variable ppt    : integer;

        impure function rnd(n : positive) return natural is
        begin
            uniform(s1, s2, r);
            return integer(trunc(r * real(n))) mod n;
        end function;

        impure function rnd_vec(w : positive) return std_logic_vector is
            variable x : std_logic_vector(w - 1 downto 0);
        begin
            for i in 0 to w - 1 loop
                if rnd(2) = 1 then x(i) := '1'; else x(i) := '0'; end if;
            end loop;
            return x;
        end function;

        function hex(x : std_logic_vector) return string is
        begin
            return to_hstring(x);
        end function;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            report "@" & time'image(now) & " " & msg severity error;
        end procedure;

        procedure tick is
        begin
            wait until falling_edge(clk);
            checks := checks + 1;
            if irq0 and rx_irq /= '0' then
                fail("rx_irq must be 0 while rx = 1, got " & std_logic'image(rx_irq));
            end if;
        end procedure;

        procedure rdreg(rg : natural; x : out std_logic_vector(31 downto 0)) is
        begin
            sel <= '1';
            we  <= '0';
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wait for 1 ns;
            x := rd;
        end procedure;

        procedure expect_reg(rg : natural; e : std_logic_vector(31 downto 0); what : string) is
            variable x : std_logic_vector(31 downto 0);
        begin
            rdreg(rg, x);
            checks := checks + 1;
            if x /= e then
                fail(what & ": reg " & integer'image(rg) & " read " & hex(x) & ", expected " & hex(e));
            end if;
        end procedure;

        procedure wr(rg : natural; d : std_logic_vector(31 downto 0); b : std_logic_vector(3 downto 0);
                     s : std_logic := '1') is
        begin
            sel <= s;
            we  <= '1';
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wd  <= d;
            be  <= b;
            tick;
            we  <= '0';
            sel <= '0';
            be  <= "0000";
        end procedure;

        procedure set_div(n : natural) is
        begin
            wr(3, std_logic_vector(to_unsigned(n, 32)), "0011");
            cur_div := n;
            expect_reg(3, std_logic_vector(to_unsigned(n, 32)), "DIV after write");
        end procedure;

        procedure idle(n : natural; what : string) is
            variable x : std_logic_vector(31 downto 0);
        begin
            for i in 1 to n loop
                rdreg(1, x);
                if tx /= '1' then
                    fail(what & ": tx must stay 1 when idle, cycle " & integer'image(i));
                end if;
                if x(0) /= '0' then
                    fail(what & ": TX_BUSY must stay 0 when idle, cycle " & integer'image(i));
                end if;
                tick;
            end loop;
        end procedure;

        procedure frame(d : std_logic_vector(7 downto 0); dv : natural; inj_at : integer;
                        inj_d : std_logic_vector(7 downto 0); what : string) is
            variable bits : std_logic_vector(9 downto 0);
            variable x    : std_logic_vector(31 downto 0);
            variable k    : natural;
            variable bad_tx, bad_busy : boolean := false;
        begin
            bits := '1' & d & '0';
            for i in 0 to 10 * dv - 1 loop
                k := i / dv;
                rdreg(1, x);
                checks := checks + 1;
                if tx /= bits(k) and not bad_tx then
                    bad_tx := true;
                    if k = 0 then
                        fail(what & ": byte " & hex(d) & " DIV=" & integer'image(dv) & " start bit wrong at cycle "
                             & integer'image(i) & " after write: tx=" & std_logic'image(tx));
                    elsif k = 9 then
                        fail(what & ": byte " & hex(d) & " DIV=" & integer'image(dv) & " stop bit wrong at cycle "
                             & integer'image(i) & " after write: tx=" & std_logic'image(tx));
                    else
                        fail(what & ": byte " & hex(d) & " DIV=" & integer'image(dv) & " data bit "
                             & integer'image(k - 1) & " wrong at cycle " & integer'image(i)
                             & " after write: tx=" & std_logic'image(tx));
                    end if;
                end if;
                if x(0) /= '1' and not bad_busy then
                    bad_busy := true;
                    fail(what & ": TX_BUSY must be 1 during the frame, cycle " & integer'image(i)
                         & " after write, DIV=" & integer'image(dv));
                end if;
                if x(31 downto 1) /= (31 downto 1 => '0') then
                    fail(what & ": STATUS bits 31:1 must be 0, read " & hex(x));
                end if;
                if i = inj_at then
                    sel <= '1';
                    we  <= '1';
                    reg <= "000000";
                    wd  <= x"000000" & inj_d;
                    be  <= "0001";
                    tick;
                    we  <= '0';
                    sel <= '0';
                    be  <= "0000";
                else
                    tick;
                end if;
            end loop;
            rdreg(1, x);
            checks := checks + 1;
            if tx /= '1' then
                fail(what & ": tx must be 1 after the stop bit (cycle " & integer'image(10 * dv) & ")");
            end if;
            if x(0) /= '0' then
                fail(what & ": TX_BUSY must be 0 exactly " & integer'image(10 * dv)
                     & " cycles after the write (10 bits x DIV)");
            end if;
        end procedure;

        procedure send(d : std_logic_vector(7 downto 0); what : string; inj_at : integer := -1;
                       inj_d : std_logic_vector(7 downto 0) := x"00") is
        begin
            wr(0, rnd_vec(24) & d, "0001" or rnd_vec(4));
            frame(d, cur_div, inj_at, inj_d, what);
        end procedure;

        procedure rdx(rg : natural; s, r : std_logic; x : out std_logic_vector(31 downto 0)) is
        begin
            sel <= s;
            we  <= '0';
            re  <= r;
            reg <= std_logic_vector(to_unsigned(rg, 6));
            wait for 1 ns;
            x := rd;
            tick;
            re  <= '0';
            sel <= '0';
        end procedure;

        procedure drive(d : std_logic_vector(7 downto 0); dv : natural; pt : integer; stop_v : std_logic;
                        rd_at : integer; x : out std_logic_vector(31 downto 0); tx_on : boolean;
                        tx_d : std_logic_vector(7 downto 0); what : string) is
            variable p     : real := real(dv) * real(1000 + pt) / 1000.0;
            variable n     : natural := natural(ceil(10.0 * p));
            variable bits  : std_logic_vector(9 downto 0) := stop_v & d & '0';
            variable txb   : std_logic_vector(9 downto 0) := '1' & tx_d & '0';
            variable b     : natural;
            variable e     : std_logic;
            variable prev  : std_logic := rx_irq;
            variable bad_t : boolean := false;
        begin
            x := (others => 'U');
            for i in 0 to n - 1 loop
                b := natural(floor(real(i) / p));
                if b > 9 then b := 9; end if;
                rx <= bits(b);
                if i = rd_at then
                    sel <= '1';
                    we  <= '0';
                    re  <= '1';
                    reg <= "000010";
                    wait for 1 ns;
                    x := rd;
                end if;
                if tx_on and not bad_t then
                    if i < 10 * dv then e := txb(i / dv); else e := '1'; end if;
                    if tx /= e then
                        bad_t := true;
                        fail(what & ": full duplex: tx wrong at cycle " & integer'image(i) & " of the TX frame");
                    end if;
                end if;
                tick;
                re  <= '0';
                sel <= '0';
                if rx_irq = '1' and prev = '0' and i >= 4 and real(i) < 9.0 * p then
                    fail(what & ": byte " & hex(d) & " DIV=" & integer'image(dv) & ": RX_VALID/rx_irq rose at cycle "
                         & integer'image(i) & ", before the stop bit");
                end if;
                prev := rx_irq;
            end loop;
            rx <= '1';
        end procedure;

        procedure rx_idle(n : natural) is
        begin
            rx <= '1';
            for i in 1 to n loop
                tick;
            end loop;
        end procedure;

        procedure expect_rx(st : std_logic_vector(3 downto 0); d : std_logic_vector(7 downto 0); what : string) is
            variable x : std_logic_vector(31 downto 0);
        begin
            rdreg(1, x);
            checks := checks + 1;
            if x(3 downto 1) /= st(3 downto 1) or x(31 downto 4) /= (31 downto 4 => '0') then
                fail(what & ": STATUS read " & hex(x) & ", expected RX_VALID=" & std_logic'image(st(1))
                     & " OVERRUN=" & std_logic'image(st(2)) & " FRAME_ERR=" & std_logic'image(st(3)));
            end if;
            if rx_irq /= st(1) then
                fail(what & ": rx_irq must equal RX_VALID (" & std_logic'image(st(1)) & "), got "
                     & std_logic'image(rx_irq));
            end if;
            if st(1) = '1' then
                rdreg(2, x);
                if x /= x"000000" & d then
                    fail(what & ": RXDATA read " & hex(x) & ", expected " & hex(x"000000" & d));
                end if;
            end if;
        end procedure;

        procedure recv(d : std_logic_vector(7 downto 0); dv : natural; pt : integer; what : string) is
            variable x : std_logic_vector(31 downto 0);
        begin
            drive(d, dv, pt, '1', -1, x, false, x"00", what);
            rx_idle(6);
            expect_rx("0010", d, what);
            rdx(2, '1', '1', x);
            if x /= x"000000" & d then
                fail(what & ": RXDATA read with re=1 returned " & hex(x) & ", expected " & hex(x"000000" & d));
            end if;
            expect_rx("0000", x"00", what & " (after reading RXDATA with re=1)");
        end procedure;

    begin
        rst <= '1';
        for i in 1 to 3 loop
            tick;
            if tx /= '1' then fail("tx must be 1 during reset"); end if;
        end loop;
        rst <= '0';

        expect_reg(1, x"00000000", "reset STATUS");
        expect_reg(3, DIV0_V, "reset DIV (CLK_HZ / BAUD = " & integer'image(DIV0) & ")");
        expect_reg(0, x"00000000", "TXDATA reads 0");
        expect_reg(2, x"00000000", "RXDATA after reset");
        for i in 4 to 63 loop
            expect_reg(i, x"00000000", "non-existent register");
        end loop;
        idle(50, "after reset");

        wr(3, x"ABCD1234", "1111");
        expect_reg(3, x"00001234", "DIV is 16 bits, bits 31:16 read 0");
        wr(3, x"5555AA77", "0001");
        expect_reg(3, x"00001277", "DIV be=0001");
        wr(3, x"00003C00", "0010");
        expect_reg(3, x"00003C77", "DIV be=0010");
        wr(3, x"FFFFFFFF", "1100");
        expect_reg(3, x"00003C77", "DIV be=1100 changes nothing");
        wr(3, x"00000099", "1111", '0');
        expect_reg(3, x"00003C77", "DIV write with sel=0 is ignored");
        wr(7, x"00000099", "1111");
        expect_reg(3, x"00003C77", "write to reg 7 must not touch DIV");
        wr(35, x"00000099", "1111");
        expect_reg(3, x"00003C77", "write to reg 35 (0x8C) must not touch DIV");
        expect_reg(35, x"00000000", "reg 35 reads 0");

        set_div(6);
        wr(1, x"FFFFFFFF", "1111");
        expect_reg(1, x"00000000", "STATUS is read-only");
        idle(30, "after write to STATUS");
        wr(0, x"00000055", "0001", '0');
        idle(30, "TXDATA write with sel=0");
        wr(0, x"00000055", "1110");
        idle(30, "TXDATA write with be(0)=0");
        wr(2, x"00000055", "1111");
        idle(30, "write to RXDATA");
        wr(32, x"00000055", "1111");
        idle(30, "write to reg 32 (0x80)");
        wr(16, x"00000055", "1111");
        idle(30, "write to reg 16 (0x40)");
        re <= '1';
        expect_reg(0, x"00000000", "read of TXDATA with re=1");
        tick;
        re <= '0';
        idle(30, "read with re=1 must not start a frame");

        set_div(4);
        send(x"55", "basic");
        send(x"00", "basic");
        send(x"FF", "basic");
        send(x"80", "basic");
        send(x"01", "basic");
        send(x"A5", "basic");
        wr(0, x"FFFFFF3C", "1111");
        frame(x"3C", 4, -1, x"00", "wd bits 31:8 ignored");
        idle(12, "after frame");

        set_div(5);
        send(x"0F", "write while busy (cycle 1)", 1, x"F0");
        idle(15, "no second frame after ignored write");
        send(x"0F", "write while busy (middle)", 23, x"F0");
        idle(15, "no second frame after ignored write");
        send(x"0F", "write while busy (last busy cycle)", 49, x"F0");
        idle(15, "no second frame after ignored write");

        set_div(7);
        for i in 0 to 4 loop
            send(std_logic_vector(to_unsigned(16#3A# + 37 * i, 8)), "back-to-back");
        end loop;
        idle(10, "after back-to-back");

        set_div(9);
        send(x"C3", "DIV=9");
        set_div(4);
        send(x"C3", "DIV=4");
        set_div(16);
        send(x"C3", "DIV=16");

        set_div(DIV0);
        send(x"4B", "DIV=" & integer'image(DIV0) & " (" & integer'image(BAUD) & " baud at " & integer'image(CLK_HZ) & " Hz)");

        for n in 1 to N_RANDOM loop
            set_div(4 + rnd(21));
            bt := rnd_vec(8);
            if rnd(3) = 0 then
                inj := rnd(10 * cur_div);
            else
                inj := -1;
            end if;
            send(bt, "random #" & integer'image(n), inj, rnd_vec(8));
            idle(rnd(4), "random gap");
        end loop;

        set_div(8);
        wr(0, x"00000000", "0001");
        for i in 1 to 13 loop
            tick;
        end loop;
        rst <= '1';
        tick;
        rst <= '0';
        if tx /= '1' then fail("tx must be 1 right after reset in the middle of a frame"); end if;
        expect_reg(1, x"00000000", "STATUS after reset in the middle of a frame");
        expect_reg(3, DIV0_V, "DIV after reset in the middle of a frame");
        idle(100, "after reset in the middle of a frame");
        set_div(4);
        send(x"96", "first frame after reset");
        idle(10, "end");

        irq0 := false;
        rx <= '1';
        set_div(8);
        rx_idle(20);
        expect_rx("0000", x"00", "RX idle");
        for i in 0 to 5 loop
            bt := std_logic_vector(to_unsigned(16#A5# + 61 * i, 8));
            recv(bt, 8, 0, "RX basic #" & integer'image(i));
        end loop;
        recv(x"00", 8, 0, "RX 0x00");
        recv(x"FF", 8, 0, "RX 0xFF");
        recv(x"80", 8, 0, "RX 0x80");
        recv(x"01", 8, 0, "RX 0x01");
        for dv in 4 to 10 loop
            set_div(dv);
            recv(std_logic_vector(to_unsigned(16#3C# + dv, 8)), dv, 0, "RX DIV=" & integer'image(dv));
        end loop;

        set_div(16);
        recv(x"6D", 16, 30, "RX baud -3% (sender slower)");
        recv(x"92", 16, -30, "RX baud +3% (sender faster)");
        set_div(27);
        recv(x"B4", 27, 30, "RX DIV=27 sender slower 3%");
        recv(x"4B", 27, -30, "RX DIV=27 sender faster 3%");

        set_div(DIV0);
        recv(x"5E", DIV0, 0, "RX DIV=" & integer'image(DIV0));

        set_div(16);
        for g in 1 to 5 loop
            rx <= '0';
            for i in 1 to g loop tick; end loop;
            rx_idle(14 * 16);
            expect_rx("0000", x"00", "RX glitch of " & integer'image(g) & " cycles must be ignored");
        end loop;
        recv(x"C7", 16, 0, "RX after glitches");

        set_div(8);
        drive(x"A3", 8, 0, '0', -1, got, false, x"00", "RX framing error");
        rx <= '0';
        for i in 1 to 2 * 8 loop tick; end loop;
        rx_idle(14 * 8);
        expect_rx("1000", x"00", "RX stop bit = 0 then break: only FRAME_ERR, no byte");
        rdx(2, '1', '1', got);
        expect_rx("0000", x"00", "FRAME_ERR cleared by RXDATA read");
        recv(x"3D", 8, 0, "RX after framing error");

        drive(x"11", 8, 0, '1', -1, got, false, x"00", "RX overrun 1");
        rx_idle(2);
        drive(x"22", 8, 0, '1', -1, got, false, x"00", "RX overrun 2");
        rx_idle(6);
        expect_rx("0110", x"11", "RX overrun: first byte kept, OVERRUN=1");
        rdx(2, '1', '1', got);
        expect_rx("0000", x"00", "OVERRUN cleared by RXDATA read");
        recv(x"33", 8, 0, "RX after overrun");

        drive(x"7E", 8, 0, '1', -1, got, false, x"00", "RX re gating");
        rx_idle(6);
        expect_rx("0010", x"7E", "RX re gating: byte received");
        rdx(2, '1', '0', got);
        expect_rx("0010", x"7E", "read of RXDATA with re=0 must not clear RX_VALID");
        rdx(2, '0', '1', got);
        expect_rx("0010", x"7E", "re=1 with sel=0 must not clear RX_VALID");
        rdx(1, '1', '1', got);
        expect_rx("0010", x"7E", "re=1 on STATUS must not clear RX_VALID");
        rdx(34, '1', '1', got);
        expect_rx("0010", x"7E", "re=1 on reg 34 (0x88) must not clear RX_VALID");
        rdx(3, '1', '1', got);
        expect_rx("0010", x"7E", "re=1 on DIV must not clear RX_VALID");
        rdx(2, '1', '1', got);
        expect_rx("0000", x"00", "re=1 on RXDATA clears RX_VALID");
        expect_reg(2, x"0000007E", "RXDATA keeps the last byte after the read");

        drive(x"A1", 8, 0, '1', -1, got, false, x"00", "RX read during next frame (A)");
        rx_idle(6);
        drive(x"B2", 8, 0, '1', 16, got, false, x"00", "RX read during next frame (B)");
        if got /= x"000000A1" then
            fail("RXDATA read during the next frame returned " & hex(got) & ", expected 000000A1");
        end if;
        rx_idle(6);
        expect_rx("0010", x"B2", "RX byte B after reading A during B: no overrun");
        rdx(2, '1', '1', got);

        set_div(12);
        for off in 100 to 119 loop
            drive(x"C1", 12, 0, '1', -1, got, false, x"00", "RX race A");
            rx_idle(6);
            drive(x"D2", 12, 0, '1', off, got, false, x"00", "RX race B, read at " & integer'image(off));
            if got /= x"000000C1" then
                fail("RX race: read at cycle " & integer'image(off) & " of B returned " & hex(got) & ", expected 000000C1");
            end if;
            rx_idle(6);
            rdreg(1, got);
            if got(3 downto 1) = "001" then
                expect_rx("0010", x"D2", "RX race: B kept (read at cycle " & integer'image(off) & ")");
            elsif got(3 downto 1) /= "000" then
                fail("RX race: read of A at cycle " & integer'image(off) & " of B: STATUS " & hex(got)
                     & "; must be RX_VALID=1 with B, or all 0 (B completed before the read and was lost)."
                     & " A new byte completing in the same cycle as the RXDATA read must win");
            end if;
            rdx(2, '1', '1', got);
            rx_idle(4);
        end loop;

        set_div(10);
        bt2 := x"00";
        for i in 0 to 9 loop
            bt := std_logic_vector(to_unsigned(16#17# + 29 * i, 8));
            if i = 0 then
                drive(bt, 10, 0, '1', -1, got, false, x"00", "RX back-to-back #0");
            else
                drive(bt, 10, 0, '1', 10, got, false, x"00", "RX back-to-back #" & integer'image(i));
                if got /= x"000000" & bt2 then
                    fail("RX back-to-back #" & integer'image(i - 1) & ": read " & hex(got) & ", expected " & hex(bt2));
                end if;
            end if;
            bt2 := bt;
        end loop;
        rx_idle(6);
        expect_rx("0010", bt2, "RX back-to-back: last byte");
        rdx(2, '1', '1', got);

        set_div(8);
        wr(0, x"0000005A", "0001");
        drive(x"C3", 8, 0, '1', -1, got, true, x"5A", "full duplex");
        rx_idle(6);
        expect_rx("0010", x"C3", "full duplex: RX byte");
        expect_reg(1, x"00000002", "full duplex: TX finished, RX_VALID=1");
        rdx(2, '1', '1', got);

        recv(x"E8", 8, 0, "RX before reset");
        drive(x"E9", 8, 0, '1', -1, got, false, x"00", "RX before reset (left unread)");
        rx_idle(6);
        rx <= '0';
        for i in 1 to 3 * 8 loop tick; end loop;
        rst <= '1';
        tick;
        rst <= '0';
        rx <= '1';
        expect_reg(1, x"00000000", "STATUS after reset in the middle of a received frame");
        expect_reg(2, x"00000000", "RXDATA after reset");
        rx_idle(14 * 8);
        expect_rx("0000", x"00", "no byte after reset in the middle of a frame");
        set_div(8);
        recv(x"5C", 8, 0, "RX after reset");

        for n in 1 to N_RANDOM loop
            set_div(12 + rnd(19));
            bt := rnd_vec(8);
            ppt := rnd(41) - 20;
            if rnd(2) = 0 then
                recv(bt, cur_div, ppt, "RX random #" & integer'image(n));
            else
                bt2 := rnd_vec(8);
                drive(bt2, cur_div, ppt, '1', -1, got, false, x"00", "RX random pair A #" & integer'image(n));
                rx_idle(rnd(3));
                drive(bt, cur_div, -ppt, '1', 2 + rnd(cur_div * 8), got, false, x"00",
                      "RX random pair B #" & integer'image(n));
                if got /= x"000000" & bt2 then
                    fail("RX random pair #" & integer'image(n) & ": read during B returned " & hex(got)
                         & ", expected " & hex(bt2));
                end if;
                rx_idle(6);
                expect_rx("0010", bt, "RX random pair B #" & integer'image(n));
                rdx(2, '1', '1', got);
            end if;
            rx_idle(rnd(2 * cur_div));
        end loop;
        expect_rx("0000", x"00", "RX end");

        report "tb_uart: checks=" & integer'image(checks) & " errors=" & integer'image(errors);
        if errors = 0 then
            report "tb_uart: errors: none";
        else
            report "tb_uart: FAILED" severity failure;
        end if;
        done <= true;
        wait;
    end process;
end architecture sim;