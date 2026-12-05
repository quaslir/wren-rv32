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
        gpio_oe  : out std_logic_vector(31 downto 0);
        irq      : out std_logic
    );
end entity gpio;

architecture synth of gpio is
    signal odr  : std_logic_vector(31 downto 0) := (others => '0');
    signal dir  : std_logic_vector(31 downto 0) := (others => '0');
    signal imr  : std_logic_vector(31 downto 0) := (others => '0');
    signal rtsr : std_logic_vector(31 downto 0) := (others => '0');
    signal ftsr : std_logic_vector(31 downto 0) := (others => '0');
    signal pr   : std_logic_vector(31 downto 0) := (others => '0');
    signal prev : std_logic_vector(31 downto 0) := (others => '0');
    signal ev   : std_logic_vector(31 downto 0) := (others => '0');
begin
    process(clk)
    begin
        if rising_edge(clk) then

            prev <= gpio_in;

            if rst = '1' then
                odr  <= (others => '0');
                dir  <= (others => '0');
                imr  <= (others => '0');
                rtsr <= (others => '0');
                ftsr <= (others => '0');
                pr   <= (others => '0');
                prev <= (others => '0');
            else

                if sel = '1' and we = '1' then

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
                                when "000110" =>
                                    imr(8 * k + 7 downto 8 * k) <= wd(8 * k + 7 downto 8 * k);
                                when "000111" =>
                                    rtsr(8 * k + 7 downto 8 * k) <= wd(8 * k + 7 downto 8 * k);
                                when "001000" =>
                                    ftsr(8 * k + 7 downto 8 * k) <= wd(8 * k + 7 downto 8 * k);
                                when others => null;
                            end case;

                        end if;
                    end loop;

                end if;
                for k in 0 to 3 loop
                    if (sel = '1' and we = '1' and be(k) = '1' and reg = "001001") then
                        pr(8 * k + 7 downto 8 * k) <= (pr(8 * k + 7 downto 8 * k) and not wd(8 * k + 7 downto 8 * k)) or ev(8 * k + 7 downto 8 * k);
                    else
                        pr(8 * k + 7 downto 8 * k) <= pr(8 * k + 7 downto 8 * k) or ev(8 * k + 7 downto 8 * k);
                    end if;
                end loop;

            end if;
        end if;
    end process;

    ev <= (gpio_in and not prev and rtsr) or (not gpio_in and prev and ftsr);

    rd <= gpio_in when reg = "000000" else
          odr when reg = "000001" else
          dir when reg = "000010" else
          imr when reg = "000110" else
          rtsr when reg = "000111" else
          ftsr when reg = "001000" else
          pr when reg = "001001" else
          (others => '0');

    gpio_out <= odr;
    gpio_oe  <= dir;
    irq      <= '1' when (pr and imr) /= x"00000000" else '0';
end architecture synth;
