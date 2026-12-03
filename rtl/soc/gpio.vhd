library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gpio is
    port(
        clk      : in  std_logic;
        rst      : in  std_logic;
        sel      : in  std_logic;
        we       : in  std_logic;
        reg      : in  std_logic_vector(5 downto 0);
        wd       : in  std_logic_vector(31 downto 0);
        be       : in  std_logic_vector(3 downto 0);
        gpio_in  : in  std_logic_vector(31 downto 0);
        rd       : out std_logic_vector(31 downto 0);
        gpio_out : out std_logic_vector(31 downto 0);
        gpio_oe  : out std_logic_vector(31 downto 0)
    );
end entity gpio;

architecture synth of gpio is
    signal odr : std_logic_vector(31 downto 0) := (others => '0');
    signal dir : std_logic_vector(31 downto 0) := (others => '0');
begin
    process(clk)
    begin
        if rising_edge(clk) then

            if rst = '1' then
                odr <= (others => '0');
                dir <= (others => '0');
            elsif sel = '1' and we = '1' then

                for k in 0 to 3 loop
                    if be(k) = '1' then
                        case reg is
                            when "000001" =>
                                odr(8 * k + 7 downto 8 * k) <= wd(8 * k + 7 downto 8 * k);
                            when "000010" =>
                                dir(8 * k + 7 downto 8 * k) <= wd(8 * k + 7 downto 8 * k); 
                            when "000100" =>
                                odr(8 * k + 7 downto 8 * k) <= wd(8 * k + 7 downto 8 * k) or odr(8 * k + 7 downto 8 * k);

                            when "000101" =>
                                 odr(8 * k + 7 downto 8 * k) <= odr(8 * k + 7 downto 8 * k) and not wd(8 * k + 7 downto 8 * k);
                            when others => null;
                        end case;

                    end if;
                end loop;

            end if;

        end if;
    end process;

    rd <= gpio_in when reg = "000000" else
          odr when reg = "000001" else
          dir when reg = "000010" else
          (others => '0');

    gpio_out <= odr;
    gpio_oe  <= dir;

end architecture synth;
