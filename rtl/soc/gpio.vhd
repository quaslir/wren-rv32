library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gpio is
    port(
        clk   : in  std_logic;
        rst   : in  std_logic;
        sel   : in  std_logic;
        we    : in  std_logic;
        reg  : in  std_logic_vector(5 downto 0);
        wd    : in  std_logic_vector(31 downto 0);
        be    : in  std_logic_vector(3 downto 0);
        sw_in : in  std_logic_vector(9 downto 0);
        rd    : out std_logic_vector(31 downto 0);
        led   : out std_logic_vector(9 downto 0)
    );
end entity gpio;

architecture synth of gpio is
    signal led_reg : std_logic_vector(9 downto 0) := (others => '0');

begin
    process(clk)
    begin
        if rising_edge(clk) then

            if rst = '1' then
                led_reg <= (others => '0');


            elsif sel = '1' and we = '1' and reg = "000000" then
                if be(0) = '1' then
                        led_reg(7 downto 0) <= wd(7 downto 0);
                    end if;
                    if be(1) = '1' then
                        led_reg(9 downto 8) <= wd(9 downto 8);
                    end if;


            end if;
            

        end if;
    end process;
    rd <= (31 downto 10 => '0') & led_reg when reg = "000000" else 
        (31 downto 10 => '0') & sw_in when reg = "000001"
        else (others => '0');
    led <= led_reg;
end architecture synth;
