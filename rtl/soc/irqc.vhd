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
        btn : in  std_logic;
        rd  : out std_logic_vector(31 downto 0);
        irq : out std_logic
    );
end entity irqc;

architecture synth of irqc is
    signal flag      : std_logic := '0';
    signal btn_prev  : std_logic := '0'; -- button value last cycle
    signal rise      : std_logic := '0'; -- button rising edge
    signal irq_set   : std_logic := '0';
    signal irq_clear : std_logic := '0';
    signal wr        : std_logic := '0';
begin
    process(clk)
    begin
        if rising_edge(clk) then
            btn_prev <= btn;            -- sample button for edge detect
            if rst = '1' then
                flag <= '0';
            else
                if irq_set = '1' then   -- set wins over clear
                    flag <= '1';
                elsif irq_clear = '1' then
                    flag <= '0';
                end if;

            end if;
        end if;
    end process;

    wr   <= '1' when sel = '1' and we = '1' and be(0) = '1' and reg = "000000" else '0';
    rise <= btn and not btn_prev;       -- detect button press

    irq_set <= rise or (wr and wd(1));  -- set irq on press or write bit 1

    irq_clear <= wr and wd(0);          -- clear irq by writing bit 0

    rd  <= (31 downto 1 => '0') & flag when reg = "000000" else
           (others => '0');
    irq <= flag;
end architecture synth;
