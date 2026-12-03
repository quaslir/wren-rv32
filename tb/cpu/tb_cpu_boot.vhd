library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_cpu_boot is
    generic(
        BOOT       : string   := "build/boot_sim/boot.hex";
        IMAGE      : string   := "build/boot_img/uart.hex";
        RAM_INIT   : string   := "sw/main.hex";
        MODE       : natural  := 0;
        DIV        : positive := 32;
        MEM_DEPTH  : positive := 1024;
        ROM_DEPTH  : positive := 256;
        MAX_CYCLES : positive := 2000000
    );
end entity tb_cpu_boot;

architecture sim of tb_cpu_boot is
    constant T        : time := 10 ns;
    constant RESET_PC : std_logic_vector(31 downto 0) := x"40000000";
    constant MAX_IMG  : natural := 4096;

    type words_t is array (0 to MAX_IMG - 1) of std_logic_vector(31 downto 0);

    constant HELLO : string := "hello from wren" & CR & LF
                             & "div=" & integer'image(DIV) & CR & LF
                             & "fib(20)=6765" & CR & LF
                             & "hex=0xC0FFEE42" & CR & LF
                             & "bye" & CR & LF;
    constant BANNER : string := "wren boot" & CR & LF;

    function pick(m : natural; a, b, c : string) return string is
    begin
        if m = 0 then
            return a;
        elsif m = 1 then
            return b;
        else
            return c;
        end if;
    end function;

    constant EXP_TEXT : string := pick(MODE,
                                   BANNER & "OK" & CR & LF & HELLO,
                                   BANNER & "run" & CR & LF & HELLO,
                                   BANNER & "ERR crc" & CR & LF & "OK" & CR & LF & HELLO);

    function ram_file return string is
    begin
        if MODE = 1 then
            return IMAGE;
        else
            return RAM_INIT;
        end if;
    end function;

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '1';
    signal result  : std_logic_vector(31 downto 0);
    signal uart_tx : std_logic;
    signal uart_rx : std_logic := '1';
    signal done    : boolean := false;
    signal lines   : natural := 0;
    signal sent    : natural := 0;

    function show(c : character) return string is
    begin
        if c = CR then
            return "\r";
        elsif c = LF then
            return "\n";
        else
            return (1 => c);
        end if;
    end function;

    function crc_byte(crc_in : std_logic_vector(31 downto 0); b : std_logic_vector(7 downto 0))
        return std_logic_vector is
        variable crc : std_logic_vector(31 downto 0) := crc_in;
    begin
        crc(7 downto 0) := crc(7 downto 0) xor b;
        for k in 0 to 7 loop
            if crc(0) = '1' then
                crc := ('0' & crc(31 downto 1)) xor x"EDB88320";
            else
                crc := '0' & crc(31 downto 1);
            end if;
        end loop;
        return crc;
    end function;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.cpu
        generic map(
            INIT_FILE => ram_file,
            MEM_DEPTH => MEM_DEPTH,
            RESET_PC  => RESET_PC,
            BOOT_FILE => BOOT,
            ROM_DEPTH => ROM_DEPTH
        )
        port map(
            clk     => clk,
            rst     => rst,
            btn     => '0',
            result  => result,
            gpio_out    => open,
            gpio_oe     => open,
            uart_rx => uart_rx,
            uart_tx => uart_tx
        );

    host : process
        file imgf       : text;
        variable l      : line;
        variable w      : std_logic_vector(31 downto 0);
        variable img    : words_t;
        variable n      : natural := 0;
        variable crc    : std_logic_vector(31 downto 0);
        variable status : file_open_status;

        procedure send(b : std_logic_vector(7 downto 0)) is
        begin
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
            for c in 1 to DIV / 2 loop
                wait until rising_edge(clk);
            end loop;
        end procedure;

        procedure send_char(c : character) is
        begin
            send(std_logic_vector(to_unsigned(character'pos(c), 8)));
        end procedure;

        procedure send_u32(v : std_logic_vector(31 downto 0)) is
        begin
            for i in 0 to 3 loop
                send(v(8 * i + 7 downto 8 * i));
            end loop;
        end procedure;

        procedure send_image(corrupt : boolean) is
            variable c : std_logic_vector(31 downto 0) := x"FFFFFFFF";
        begin
            send_char('x');
            send_char('W');
            send_char('W');
            send_char('R');
            send_char('E');
            send_char('N');
            send_u32(std_logic_vector(to_unsigned(4 * n, 32)));
            for i in 0 to n - 1 loop
                for k in 0 to 3 loop
                    send(img(i)(8 * k + 7 downto 8 * k));
                    c := crc_byte(c, img(i)(8 * k + 7 downto 8 * k));
                end loop;
            end loop;
            c := not c;
            if corrupt then
                c(0) := not c(0);
            end if;
            send_u32(c);
            sent <= sent + 1;
        end procedure;
    begin
        uart_rx <= '1';
        if MODE = 1 then
            wait;
        end if;
        file_open(status, imgf, IMAGE, read_mode);
        assert status = open_ok report "cannot open IMAGE " & IMAGE severity failure;
        while not endfile(imgf) loop
            readline(imgf, l);
            if l'length > 0 then
                hread(l, w);
                img(n) := w;
                n := n + 1;
            end if;
        end loop;
        file_close(imgf);
        report "tb_cpu_boot: image " & IMAGE & ": " & integer'image(4 * n) & " bytes";

        wait until lines >= 1;
        if MODE = 2 then
            send_image(true);
            wait until lines >= 2;
        end if;
        send_image(false);
        wait;
    end process;

    stim : process
        alias pc      is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr   is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal is <<signal dut.illegal : std_logic>>;
        variable errors   : natural := 0;
        variable cycles   : natural := 0;
        variable in_frame : boolean := false;
        variable fpos     : natural := 0;
        variable bitval   : std_logic;
        variable shreg    : std_logic_vector(7 downto 0);
        variable nrx      : natural := 0;
        variable got      : string(1 to 512);
        variable c        : character;
        variable k, j     : natural;
        variable idle     : natural := 0;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            if errors <= 10 then
                report "cycle " & integer'image(cycles) & ": " & msg severity error;
            end if;
        end procedure;

        impure function received return string is
            variable s : string(1 to 1024);
            variable m : natural := 0;
        begin
            for i in 1 to nrx loop
                exit when i > got'length;
                if got(i) = CR then
                    s(m + 1 to m + 2) := "\r";
                    m := m + 2;
                elsif got(i) = LF then
                    s(m + 1 to m + 2) := "\n";
                    m := m + 2;
                else
                    s(m + 1) := got(i);
                    m := m + 1;
                end if;
            end loop;
            return s(1 to m);
        end function;
    begin
        rst <= '1';
        for i in 1 to 3 loop
            wait until falling_edge(clk);
        end loop;
        rst <= '0';

        while cycles < MAX_CYCLES loop
            wait until falling_edge(clk);
            wait for 1 ns;
            cycles := cycles + 1;

            if illegal = '1' then
                fail("illegal instruction 0x" & to_hstring(instr) & " at pc=0x" & to_hstring(pc));
                exit;
            end if;

            if not in_frame and uart_tx = '0' then
                in_frame := true;
                fpos := 0;
            end if;
            if in_frame then
                idle := 0;
                k := fpos / DIV;
                j := fpos mod DIV;
                if j = 0 then
                    bitval := uart_tx;
                elsif uart_tx /= bitval then
                    fail("char #" & integer'image(nrx + 1) & ": line changed inside bit " & integer'image(k));
                end if;
                if j = DIV - 1 then
                    if k >= 1 and k <= 8 then
                        shreg(k - 1) := bitval;
                    elsif k = 9 then
                        if bitval /= '1' then
                            fail("char #" & integer'image(nrx + 1) & ": stop bit is 0");
                        end if;
                        c := character'val(to_integer(unsigned(shreg)));
                        nrx := nrx + 1;
                        if nrx <= got'length then
                            got(nrx) := c;
                        end if;
                        if nrx > EXP_TEXT'length then
                            fail("extra char #" & integer'image(nrx) & " '" & show(c) & "'");
                        elsif c /= EXP_TEXT(nrx) then
                            fail("char #" & integer'image(nrx) & ": got '" & show(c) & "', expected '"
                                 & show(EXP_TEXT(nrx)) & "'");
                        end if;
                        if c = LF then
                            lines <= lines + 1;
                        end if;
                        in_frame := false;
                    end if;
                end if;
                fpos := fpos + 1;
            else
                idle := idle + 1;
            end if;

            exit when errors > 0;
            exit when nrx >= EXP_TEXT'length and idle > 20 * DIV;
        end loop;

        if nrx /= EXP_TEXT'length then
            fail("received " & integer'image(nrx) & " chars, expected " & integer'image(EXP_TEXT'length));
        end if;

        report "tb_cpu_boot: MODE=" & integer'image(MODE) & " received """ & received & """";
        if errors = 0 then
            report "tb_cpu_boot: MODE=" & integer'image(MODE) & ", " & integer'image(cycles)
                   & " cycles, errors: none";
        else
            report "tb_cpu_boot FAILED" severity failure;
        end if;
        done <= true;
        wait;
    end process;
end architecture sim;