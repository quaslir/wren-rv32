library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mmio is
    port(
        clk   : in  std_logic;
        rst   : in  std_logic;
        we    : in  std_logic;
        addr  : in  std_logic_vector(31 downto 0);
        wd    : in  std_logic_vector(31 downto 0);
        be    : in  std_logic_vector(3 downto 0);
        sw_in : in  std_logic_vector(9 downto 0);
        btn   : in  std_logic;
        rd    : out std_logic_vector(31 downto 0);
        led   : out std_logic_vector(9 downto 0);
        hex   : out std_logic_vector(23 downto 0);
        irq   : out std_logic;
        mtip  : out std_logic
    );
end entity mmio;

architecture synth of mmio is
    signal sel_led   : std_logic := '0';
    signal sel_sw_in : std_logic := '0';
    signal sel_hex   : std_logic := '0';
    signal sel_irq   : std_logic := '0';

    signal irq_rd : std_logic_vector(31 downto 0) := (others => '0');

    signal in_range  : std_logic                     := '0';
    signal sel_timer : std_logic                     := '0';
    signal sel_gpio  : std_logic                     := '0';
    signal gpio_rd   : std_logic_vector(31 downto 0) := (others => '0');
    signal hex_rd    : std_logic_vector(31 downto 0) := (others => '0');
    signal timer_rd  : std_logic_vector(31 downto 0) := (others => '0');

begin
    in_range <= '1' when unsigned(addr(30 downto 5)) = 0 else -- I/O window 0x80000000..0x8000000F
                '0';
    sel_led <= '1' when in_range = '1' and addr(4 downto 2) = "000" else -- 0x80000000: LEDs
               '0';
    sel_sw_in <= '1' when in_range = '1' and addr(4 downto 2) = "001" else -- 0x80000004: switches
                 '0';
    sel_hex <= '1' when in_range = '1' and addr(4 downto 2) = "010" else -- 0x80000008: hex display
               '0';

    sel_irq <= '1' when in_range = '1' and addr(4 downto 2) = "011" else -- 0x8000000C: irq control/status
               '0';
    sel_timer <= '1' when in_range = '1' and addr(4) = '1' else '0';

    gpio_inst : entity work.gpio
        port map(
            clk   => clk,
            rst   => rst,
            sel   => sel_gpio,
            we    => we,
            reg   => addr(7 downto 2),
            wd    => wd,
            be    => be,
            sw_in => sw_in,
            rd    => gpio_rd,
            led   => led
        );

    hex_inst : entity work.hex
        port map(
            clk     => clk,
            rst     => rst,
            sel     => sel_hex,
            we      => we,
            reg     => "000000",
            wd      => wd,
            be      => be,
            rd      => hex_rd,
            hex_out => hex
        );

    irqc_inst : entity work.irqc
        port map(
            clk => clk,
            rst => rst,
            sel => sel_irq,
            we  => we,
            reg => "000000",
            wd  => wd,
            be  => be,
            btn => btn,
            rd  => irq_rd,
            irq => irq
        );

    timer_inst : entity work.timer
        port map(
            clk  => clk,
            rst  => rst,
            sel  => sel_timer,
            we   => we,
            reg  => "0000" & addr(3 downto 2),
            wd   => wd,
            be   => be,
            rd   => timer_rd,
            mtip => mtip
        );

    rd <= gpio_rd when sel_gpio = '1' else -- I/O read mux
          hex_rd when sel_hex = '1' else
          irq_rd when sel_irq = '1' else
          timer_rd when sel_timer else
          (others => '0');
    sel_gpio <= sel_led or sel_sw_in;
end architecture synth;
