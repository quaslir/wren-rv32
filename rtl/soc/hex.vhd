library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hex is
    port(
        clk : in  std_logic;
        rst : in  std_logic;
        sel : in  std_logic;
        we  : in  std_logic;
        reg : in  std_logic_vector(5 downto 0);
        wd  : in  std_logic_vector(31 downto 0);
        be  : in  std_logic_vector(3 downto 0);
        rd  : out std_logic_vector(31 downto 0);
        hex_out : out std_logic_vector(23 downto 0)
    );
end entity hex;

architecture synth of hex is
    signal hex_reg : std_logic_vector(23 downto 0) := (others => '0');

begin
    process(clk)
    begin
        if rising_edge(clk) then

            if rst = '1' then
                hex_reg <= (others => '0');

            elsif sel = '1' and we = '1' and reg = "000000" then
                if be(0) = '1' then
                    hex_reg(7 downto 0) <= wd(7 downto 0);
                end if;
                if (be(1) = '1') then
                    hex_reg(15 downto 8) <= wd(15 downto 8);
                end if;
                if (be(2) = '1') then
                    hex_reg(23 downto 16) <= wd(23 downto 16);
                end if;

            end if;

        end if;
    end process;
    rd  <= (31 downto 24 => '0') & hex_reg when reg = "000000" else
           (others => '0');
    hex_out <= hex_reg;
end architecture synth;
