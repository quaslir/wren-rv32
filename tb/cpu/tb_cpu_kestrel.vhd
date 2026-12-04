library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_cpu_kestrel is
    generic(
        PROG        : string   := "build/kestrel/wren_tasks.hex";
        EXPECT      : string   := "boot A1 B1 A2 A3 B2 A4 B3 .";
        MEM_DEPTH   : positive := 8192;
        DIV         : positive := 8;
        TICK        : positive := 2000;
        TICK_SLACK  : natural  := 400;
        MIN_TICKS   : natural  := 15;
        MAX_CYCLES  : positive := 400000
    );
end entity tb_cpu_kestrel;

architecture sim of tb_cpu_kestrel is
    constant T : time := 10 ns;

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '1';
    signal result  : std_logic_vector(31 downto 0);
    signal uart_tx : std_logic;
    signal done    : boolean := false;

    function show(c : character) return string is
    begin
        if character'pos(c) < 32 or character'pos(c) > 126 then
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
            clk      => clk,
            rst      => rst,
            btn      => '0',
            result   => result,
            gpio_out => open,
            gpio_oe  => open,
            uart_rx  => '1',
            uart_tx  => uart_tx
        );

    stim : process
        alias pc       is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr    is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal  is <<signal dut.illegal : std_logic>>;
        alias take_irq is <<signal dut.CORE.take_irq : std_logic>>;
        alias mtip     is <<signal dut.mtip : std_logic>>;
        variable errors     : natural := 0;
        variable cycles     : natural := 0;
        variable in_frame   : boolean := false;
        variable fpos       : natural := 0;
        variable bitval     : std_logic;
        variable shreg      : std_logic_vector(7 downto 0);
        variable nrx        : natural := 0;
        variable got        : string(1 to 256);
        variable c          : character;
        variable k, j       : natural;
        variable ticks      : natural := 0;
        variable last_tick  : integer := -1;
        variable gap        : integer;
        variable gap_min    : integer := integer'high;
        variable gap_max    : integer := 0;
        variable finished   : boolean := false;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 10 then
                report "cycle " & integer'image(cycles) & ": " & msg severity error;
            end if;
        end procedure;
    begin
        rst <= '1';
        for i in 1 to 3 loop
            wait until falling_edge(clk);
        end loop;
        rst <= '0';

        while cycles < MAX_CYCLES and not finished loop
            wait until falling_edge(clk);
            wait for 1 ns;
            cycles := cycles + 1;

            if illegal = '1' then
                fail("illegal instruction 0x" & to_hstring(instr) & " at pc=0x" & to_hstring(pc));
                exit;
            end if;

            if take_irq = '1' and mtip = '1' then
                ticks := ticks + 1;
                if last_tick >= 0 then
                    gap := cycles - last_tick;
                    if gap < gap_min then gap_min := gap; end if;
                    if gap > gap_max then gap_max := gap; end if;
                    if gap < TICK - TICK_SLACK or gap > TICK + TICK_SLACK then
                        fail("timer tick " & integer'image(ticks) & " came " & integer'image(gap)
                             & " cycles after the previous one, expected " & integer'image(TICK)
                             & " +- " & integer'image(TICK_SLACK));
                    end if;
                end if;
                last_tick := cycles;
            end if;

            if is_x(uart_tx) then
                fail("uart_tx is " & std_logic'image(uart_tx));
            elsif not in_frame and uart_tx = '0' then
                in_frame := true;
                fpos := 0;
            end if;

            if in_frame then
                k := fpos / DIV;
                j := fpos mod DIV;
                if j = 0 then
                    bitval := uart_tx;
                end if;
                if j = DIV - 1 then
                    if k >= 1 and k <= 8 then
                        shreg(k - 1) := bitval;
                    elsif k = 9 then
                        if bitval /= '1' then
                            fail("framing error after char #" & integer'image(nrx));
                        end if;
                        c := character'val(to_integer(unsigned(shreg)));
                        in_frame := false;
                        if c /= CR and c /= LF then
                            nrx := nrx + 1;
                            if nrx <= got'length then
                                got(nrx) := c;
                            end if;
                            if nrx > EXPECT'length then
                                fail("extra char #" & integer'image(nrx) & " '" & show(c) & "'");
                            elsif c /= EXPECT(nrx) then
                                fail("char #" & integer'image(nrx) & ": got '" & show(c) & "', expected '"
                                     & show(EXPECT(nrx)) & "' (so far: """ & got(1 to minimum(nrx, got'length)) & """)");
                            end if;
                            if nrx = EXPECT'length then
                                finished := true;
                            end if;
                        end if;
                    end if;
                end if;
                fpos := fpos + 1;
            end if;
        end loop;

        if not finished then
            fail("received " & integer'image(nrx) & " of " & integer'image(EXPECT'length) & " chars in "
                 & integer'image(MAX_CYCLES) & " cycles: """ & got(1 to minimum(nrx, got'length))
                 & """, pc=0x" & to_hstring(pc) & ", timer ticks " & integer'image(ticks));
        end if;
        if ticks < MIN_TICKS then
            fail("only " & integer'image(ticks) & " timer ticks, expected at least " & integer'image(MIN_TICKS));
        end if;

        report "tb_cpu_kestrel: received """ & got(1 to minimum(nrx, got'length)) & """ in "
            & integer'image(cycles) & " cycles, timer ticks " & integer'image(ticks) & " (gap "
            & integer'image(gap_min) & ".." & integer'image(gap_max) & ")";
        if errors = 0 then
            report "tb_cpu_kestrel PASSED";
        else
            report "tb_cpu_kestrel FAILED (" & integer'image(errors) & " errors)" severity failure;
        end if;
        done <= true;
        wait;
    end process;
end architecture sim;
