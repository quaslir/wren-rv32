library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_cpu_rom is
    generic(
        PROG       : string   := "sw/main.hex";
        BOOT       : string   := "sw/rom_test.hex";
        EXPECTED   : integer  := -1717986780;
        MAX_CYCLES : positive := 2000
    );
end entity tb_cpu_rom;

architecture sim of tb_cpu_rom is
    constant T        : time := 10 ns;
    constant RESET_PC : std_logic_vector(31 downto 0) := x"40000000";

    signal clk    : std_logic := '0';
    signal rst    : std_logic := '1';
    signal result : std_logic_vector(31 downto 0);
    signal done   : boolean := false;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.cpu
        generic map(
            INIT_FILE => PROG,
            MEM_DEPTH => 256,
            RESET_PC  => RESET_PC,
            BOOT_FILE => BOOT,
            ROM_DEPTH => 64
        )
        port map(
            clk    => clk,
            rst    => rst,
            btn    => '0',
            result => result,
            gpio_out   => open,
            gpio_oe    => open
        );

    stim : process
        alias pc        is <<signal dut.pc : std_logic_vector(31 downto 0)>>;
        alias instr     is <<signal dut.instr : std_logic_vector(31 downto 0)>>;
        alias illegal   is <<signal dut.illegal : std_logic>>;
        alias reg_write is <<signal dut.CORE.datapath_inst.reg_write : std_logic>>;
        alias rd_w      is <<signal dut.CORE.datapath_inst.rd_w : std_logic_vector(4 downto 0)>>;
        alias result_w  is <<signal dut.CORE.datapath_inst.result_w : std_logic_vector(31 downto 0)>>;
        type names_t is array (11 to 17) of string(1 to 2);
        constant NAMES  : names_t := ("a1", "a2", "a3", "a4", "a5", "a6", "a7");
        type exp_t is array (11 to 17) of std_logic_vector(31 downto 0);
        constant EXP    : exp_t := (x"11111111", x"22222222", x"0000007C", x"11111111", x"22222222",
                                    x"11111111", x"22222222");
        type what_t is array (11 to 17) of string(1 to 46);
        constant WHAT   : what_t := (
            "lw from ROM (table+0)                         ",
            "lw from ROM (table+4)                         ",
            "lbu from ROM (table+9)                        ",
            "lw from RAM 0x100 after sw                    ",
            "lw from RAM 0x104 after sw                    ",
            "lw from ROM after sw zero to ROM (must ignore)",
            "lw from ROM after sb zero to ROM (must ignore)");
        variable errors : natural := 0;
        variable cycles : natural := 0;
        variable a0     : integer := 0;
        variable seen   : boolean := false;
        variable r      : natural;
        variable halt_at : integer := -1;
    begin
        rst <= '1';
        for i in 1 to 3 loop
            wait until falling_edge(clk);
        end loop;
        rst <= '0';

        while cycles < MAX_CYCLES loop
            wait until falling_edge(clk);
            cycles := cycles + 1;
            if illegal = '1' then
                errors := errors + 1;
                report "illegal instruction 0x" & to_hstring(instr) & " at pc=0x" & to_hstring(pc)
                       & " (instruction taken from the wrong memory?)" severity error;
                exit;
            end if;
            if reg_write = '1' then
                r := to_integer(unsigned(rd_w));
                if r >= 11 and r <= 17 and result_w /= EXP(r) then
                    errors := errors + 1;
                    report NAMES(r) & " = 0x" & to_hstring(result_w) & ", expected 0x" & to_hstring(EXP(r))
                           & ": " & WHAT(r) severity error;
                end if;
            end if;
            if reg_write = '1' and rd_w = "01010" then
                a0 := to_integer(signed(result_w));
            end if;
            if instr = x"00000063" and halt_at < 0 then
                halt_at := cycles;
            end if;
            if halt_at >= 0 and cycles = halt_at + 8 then
                seen := true;
                exit;
            end if;
        end loop;

        if not seen then
            errors := errors + 1;
            report "program did not reach the halt loop in " & integer'image(MAX_CYCLES) & " cycles" severity error;
        elsif a0 /= EXPECTED then
            errors := errors + 1;
            report "x10 = " & integer'image(a0) & ", expected " & integer'image(EXPECTED)
                   & " (sum of the loaded values + 15 from the function copied to RAM)" severity error;
        end if;

        if errors = 0 then
            report "tb_cpu_rom: x10 = " & integer'image(a0) & " after " & integer'image(cycles) & " cycles, errors: none";
        else
            report "tb_cpu_rom FAILED" severity failure;
        end if;
        done <= true;
        wait;
    end process;
end architecture sim;