library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_cpu_reset_pc is
    generic(
        PROG       : string   := "sw/reset_pc.hex";
        EXPECTED   : integer  := 6765;
        MAX_CYCLES : positive := 2000
    );
end entity tb_cpu_reset_pc;

architecture sim of tb_cpu_reset_pc is
    constant T        : time := 10 ns;
    constant RESET_PC : std_logic_vector(31 downto 0) := x"00000040";

    signal clk    : std_logic := '0';
    signal rst    : std_logic := '1';
    signal result : std_logic_vector(31 downto 0);
    signal done   : boolean := false;
begin
    clk <= not clk after T / 2 when not done else '0';

    dut : entity work.cpu
        generic map(
            INIT_FILE => PROG,
            MEM_DEPTH => 64,
            RESET_PC  => RESET_PC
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
        alias imem_addr is <<signal dut.imem_addr : std_logic_vector(31 downto 0)>>;
        alias reg_write is <<signal dut.CORE.datapath_inst.reg_write : std_logic>>;
        alias rd_w      is <<signal dut.CORE.datapath_inst.rd_w : std_logic_vector(4 downto 0)>>;
        alias result_w  is <<signal dut.CORE.datapath_inst.result_w : std_logic_vector(31 downto 0)>>;
        variable errors : natural := 0;
        variable cycles : natural := 0;
        variable a0     : integer := 0;
        variable seen   : boolean := false;
    begin
        rst <= '1';
        for i in 1 to 3 loop
            wait until falling_edge(clk);
            if imem_addr /= RESET_PC then
                errors := errors + 1;
                report "during reset imem_addr = 0x" & to_hstring(imem_addr) & ", expected RESET_PC 0x"
                       & to_hstring(RESET_PC) & " (the first instruction is fetched while rst = 1)" severity error;
            end if;
            if pc /= RESET_PC then
                errors := errors + 1;
                report "during reset pc = 0x" & to_hstring(pc) & ", expected RESET_PC 0x" & to_hstring(RESET_PC)
                       severity error;
            end if;
        end loop;
        rst <= '0';

        while cycles < MAX_CYCLES loop
            wait until falling_edge(clk);
            cycles := cycles + 1;
            if reg_write = '1' and rd_w = "01010" then
                a0 := to_integer(signed(result_w));
                seen := true;
                exit;
            end if;
        end loop;

        if not seen then
            errors := errors + 1;
            report "x10 was not written in " & integer'image(MAX_CYCLES) & " cycles" severity error;
        elsif a0 = -1 then
            errors := errors + 1;
            report "x10 = -1: an instruction below RESET_PC (the trap at 0x00..0x3C) was executed" severity error;
        elsif a0 /= EXPECTED then
            errors := errors + 1;
            report "x10 = " & integer'image(a0) & ", expected " & integer'image(EXPECTED) severity error;
        end if;

        if errors = 0 then
            report "tb_cpu_reset_pc: x10 = " & integer'image(a0) & " after " & integer'image(cycles)
                   & " cycles, errors: none";
        else
            report "tb_cpu_reset_pc FAILED" severity failure;
        end if;
        done <= true;
        wait;
    end process;
end architecture sim;