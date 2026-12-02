library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_cpu_uart is
    generic(
        PROG       : string   := "build/uart/uart.hex";
        EXPECTED   : integer  := 0;
        MEM_DEPTH  : positive := 1024;
        DIV        : positive := 8;
        MODE       : natural  := 0;
        RX_GAP     : natural  := 0;
        MAX_CYCLES : positive := 300000
    );
end entity tb_cpu_uart;

architecture sim of tb_cpu_uart is
    constant T        : time := 10 ns;
    constant HALT_BEQ : std_logic_vector(31 downto 0) := x"00000063";
    constant RX_TEXT  : string := "Hello, wren! 0123456789 abcdefghijklmnopqrstuvwxyz ~{|}.";
    function pick(m : natural; a, b : string) return string is
    begin
        if m = 0 then return a; else return b; end if;
    end function;
    function pick_n(m : natural; a, b : natural) return natural is
    begin
        if m = 0 then return a; else return b; end if;
    end function;
    constant HELLO    : string := "hello from wren" & CR & LF
                                & "div=" & integer'image(DIV) & CR & LF
                                & "fib(20)=6765" & CR & LF
                                & "hex=0xC0FFEE42" & CR & LF
                                & "bye" & CR & LF;
    constant ECHO     : string := "echo" & CR & LF & RX_TEXT & CR & LF & "bye" & CR & LF;
    constant TEXT     : string := pick(MODE, HELLO, ECHO);
    constant RET      : natural := pick_n(MODE, TEXT'length, RX_TEXT'length);

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '1';
    signal result  : std_logic_vector(31 downto 0);
    signal led     : std_logic_vector(9 downto 0);
    signal hex     : std_logic_vector(23 downto 0);
    signal uart_tx : std_logic;
    signal done    : boolean := false;
    signal uart_rx : std_logic := '1';
    signal rx_go   : boolean := false;
    signal rx_sent : natural := 0;


    function show(c : character) return string is
    begin
        if c = CR then
            return "\r";
        elsif c = LF then
            return "\n";
        elsif character'pos(c) < 32 or character'pos(c) > 126 then
            return "\x" & to_hstring(std_logic_vector(to_unsigned(character'pos(c), 8)));
        else
            return (1 => c);
        end if;
    end function;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.cpu
        generic map(
            INIT_FILE => PROG,
            MEM_DEPTH => MEM_DEPTH
        )
        port map(
            clk     => clk,
            rst     => rst,
            btn     => '0',
            sw_in   => (others => '0'),
            result  => result,
            led     => led,
            hex     => hex,
            uart_rx => uart_rx,
            uart_tx => uart_tx
        );

    rx_drv : process
        variable b : std_logic_vector(7 downto 0);
    begin
        uart_rx <= '1';
        if MODE = 0 then
            wait;
        end if;
        wait until rx_go;
        for i in RX_TEXT'range loop
            b := std_logic_vector(to_unsigned(character'pos(RX_TEXT(i)), 8));
            for k in 0 to 9 loop
                if k = 0 then
                    uart_rx <= '0';
                elsif k = 9 then
                    uart_rx <= '1';
                else
                    uart_rx <= b(k - 1);
                end if;
                for c in 1 to DIV loop
                    wait until rising_edge(clk);
                end loop;
            end loop;
            for c in 1 to RX_GAP loop
                wait until rising_edge(clk);
            end loop;
            rx_sent <= rx_sent + 1;
        end loop;
        wait;
    end process;

    stim : process
        alias pc        is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr     is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal   is <<signal dut.illegal : std_logic>>;
        alias reg_write is <<signal dut.CORE.datapath_inst.reg_write : std_logic>>;
        alias rd_w      is <<signal dut.CORE.datapath_inst.rd_w : std_logic_vector(4 downto 0)>>;
        alias result_w  is <<signal dut.CORE.datapath_inst.result_w : std_logic_vector(31 downto 0)>>;
        variable errors   : natural := 0;
        variable cycles   : natural := 0;
        variable in_frame : boolean := false;
        variable fpos     : natural := 0;
        variable bitval   : std_logic;
        variable shreg    : std_logic_vector(7 downto 0);
        variable nrx      : natural := 0;
        variable got      : string(1 to 256);
        variable a0       : std_logic_vector(31 downto 0) := (others => 'U');
        variable halts    : natural := 0;
        variable prev_pc  : std_logic_vector(31 downto 0) := (others => '0');
        variable halt_at  : integer := -1;
        variable c        : character;
        variable k, j     : natural;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 10 then
                report "cycle " & integer'image(cycles) & ": " & msg severity error;
            end if;
        end procedure;

        impure function received return string is
            variable s : string(1 to 2048);
            variable n : natural := 0;
        begin
            for i in 1 to nrx loop
                if i > got'length then
                    exit;
                end if;
                if got(i) = CR then
                    s(n + 1 to n + 2) := "\r";
                    n := n + 2;
                elsif got(i) = LF then
                    s(n + 1 to n + 2) := "\n";
                    n := n + 2;
                else
                    s(n + 1) := got(i);
                    n := n + 1;
                end if;
            end loop;
            return s(1 to n);
        end function;
    begin
        rst <= '1';
        for i in 1 to 3 loop
            wait until falling_edge(clk);
            if uart_tx /= '1' then fail("uart_tx must be 1 during reset"); end if;
        end loop;
        rst <= '0';

        while cycles < MAX_CYCLES loop
            wait until falling_edge(clk);
            wait for 1 ns;
            cycles := cycles + 1;

            if illegal = '1' then
                report "illegal instruction 0x" & to_hstring(instr) & " at pc=0x" & to_hstring(pc) severity failure;
            end if;
            if reg_write = '1' and rd_w = "01010" then
                a0 := result_w;
            end if;
            if instr = HALT_BEQ and pc /= prev_pc and halt_at < 0 then
                halts := halts + 1;
                if halts >= 3 then
                    halt_at := cycles;
                end if;
            end if;
            prev_pc := pc;

            if is_x(uart_tx) then
                fail("uart_tx is " & std_logic'image(uart_tx));
            elsif not in_frame then
                if uart_tx = '0' then
                    in_frame := true;
                    fpos := 0;
                    bitval := '0';
                end if;
            end if;

            if in_frame then
                k := fpos / DIV;
                j := fpos mod DIV;
                if j = 0 then
                    bitval := uart_tx;
                elsif uart_tx /= bitval then
                    fail("char #" & integer'image(nrx + 1) & ": line changed inside bit " & integer'image(k)
                         & " (cycle " & integer'image(j) & " of " & integer'image(DIV) & ")");
                end if;
                if j = DIV - 1 then
                    if k = 0 and bitval /= '0' then
                        fail("char #" & integer'image(nrx + 1) & ": start bit is not 0");
                    elsif k >= 1 and k <= 8 then
                        shreg(k - 1) := bitval;
                    elsif k = 9 then
                        if bitval /= '1' then
                            fail("char #" & integer'image(nrx + 1) & ": stop bit is 0 (framing error)");
                        end if;
                        c := character'val(to_integer(unsigned(shreg)));
                        nrx := nrx + 1;
                        if nrx <= got'length then
                            got(nrx) := c;
                        end if;
                        if nrx > TEXT'length then
                            fail("extra char #" & integer'image(nrx) & " '" & show(c) & "' after the expected text");
                        elsif c /= TEXT(nrx) then
                            fail("char #" & integer'image(nrx) & ": got '" & show(c) & "' (0x"
                                 & to_hstring(shreg) & "), expected '" & show(TEXT(nrx)) & "'");
                        end if;
                        in_frame := false;
                        if c = LF and not rx_go then
                            rx_go <= true;
                        end if;
                    end if;
                end if;
                fpos := fpos + 1;
            end if;

            exit when halt_at >= 0 and cycles > halt_at + 12 * DIV and not in_frame;
        end loop;

        if halt_at < 0 then
            fail("program did not halt within " & integer'image(MAX_CYCLES) & " cycles");
        end if;
        if nrx /= TEXT'length then
            fail("received " & integer'image(nrx) & " chars, expected " & integer'image(TEXT'length));
        end if;
        if a0 /= std_logic_vector(to_unsigned(RET, 32)) then
            fail("main returned 0x" & to_hstring(a0) & ", expected " & integer'image(RET)
                 & " (0xBAD000nn = OVERRUN/FRAME_ERR seen nn times)");
        end if;

        report "tb_cpu_uart: received """ & received & """";
        report "tb_cpu_uart: " & integer'image(nrx) & " chars, DIV=" & integer'image(DIV) & ", halt at cycle "
               & integer'image(halt_at) & ", " & integer'image(cycles) & " cycles, " & integer'image(errors) & " errors";
        if errors = 0 then
            report "tb_cpu_uart: errors: none";
        else
            report "tb_cpu_uart FAILED" severity failure;
        end if;
        done <= true;
        wait;
    end process;
end architecture sim;