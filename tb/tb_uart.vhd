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
            if rx_irq /= '0' then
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
        expect_reg(2, x"00000000", "RXDATA reads 0 in step 1");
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