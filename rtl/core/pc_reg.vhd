library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pc_reg is
    generic(
        WIDTH: positive := 32;
        RESET_PC: std_logic_vector(WIDTH - 1 downto 0) := (others => '0')
        );
    port(
        clk : in std_logic;
        rst : in std_logic;
        en: in std_logic;
        next_pc: in std_logic_vector(WIDTH - 1 downto 0);
        pc: out std_logic_vector(WIDTH - 1 downto 0)
    );
end entity pc_reg;


architecture synth of pc_reg is
    
begin
    process(clk) 
    begin
        if rising_edge(clk) then
            if rst = '1' then 
                pc <= RESET_PC;
            elsif en = '1' then 
                pc <= next_pc;  -- load next pc
        end if;
    end if;
    end process;
end architecture synth;
