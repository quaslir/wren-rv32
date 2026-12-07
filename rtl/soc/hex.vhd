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
        seg : out std_logic_vector(47 downto 0)
    );
end entity hex;

architecture synth of hex is
    signal segs : std_logic_vector(47 downto 0) := (others => '0');
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then

                segs <= (others => '0');

            elsif sel = '1' and we = '1' then

                for k in 0 to 3 loop
                        if(be(k) = '1') then
                            
                            case reg is
                                
                                when "000000" => segs(8 * k + 7 downto 8 * k) <= wd(8 * k + 7 downto 8 * k);
                            when "000001" => 
                                if(k < 2) then
                                segs(32 + 8 * k + 7 downto 32 + 8 * k) <= wd(8 * k + 7 downto 8 * k);
                                end if;
                                when others => null;
                            end case;
                            
                            
                        end if;
                end loop;
                
            end if;

        end if;
    end process;

    seg <= segs;
    rd <= segs(31 downto 0) when reg = "000000" else
       x"0000" & segs(47 downto 32) when reg = "000001" else
       (others => '0');
end architecture synth;
