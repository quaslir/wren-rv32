library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity irqc is
    port(
        clk : in  std_logic;
        rst : in  std_logic;
        sel : in  std_logic;
        we  : in  std_logic;
        reg : in  std_logic_vector(5 downto 0);
        wd  : in  std_logic_vector(31 downto 0);
        be  : in  std_logic_vector(3 downto 0);
        gpio_irq: in std_logic;
        rx_irq: in std_logic;
        rd  : out std_logic_vector(31 downto 0);
        irq : out std_logic
    
    );
end entity irqc;

architecture synth of irqc is
    signal wr        : std_logic := '0';
    signal enable: std_logic_vector(2 downto 0) := (others => '0');
    signal soft: std_logic := '0';
    signal pending: std_logic_vector(2 downto 0) := (others => '0');
begin
    process(clk)
    begin
        if rising_edge(clk) then
       if rst = '1' then
        enable <= (others => '0');
        soft <= '0';
       elsif sel = '1' and we = '1' and be(0) = '1' then

        case reg is
            when "000001" => enable <= wd(2 downto 0);
        when "000010" => soft <= wd(0);
            when others => null;
        end case;
        
       end if;
    end if;
    end process;


    pending <= soft & rx_irq & gpio_irq;
    rd <= (31 downto 3 => '0') & pending when reg = "000000" else
        (31 downto 3 => '0') & enable when reg = "000001" else
        (31 downto 1 => '0') & soft when reg = "000010" else
        (others => '0');
    irq <= '1' when (pending and enable) /= "000" else '0';
end architecture synth;
