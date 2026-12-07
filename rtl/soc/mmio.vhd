library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mmio is
     generic(
        CLK_HZ : positive := 40_000_000;
        BAUD   : positive := 115_200
    );
    port(
        clk   : in  std_logic;
        rst   : in  std_logic;
        we    : in  std_logic;
        re: in std_logic;
        addr  : in  std_logic_vector(31 downto 0);
        wd    : in  std_logic_vector(31 downto 0);
        be    : in  std_logic_vector(3 downto 0);
        gpio_in : in  std_logic_vector(31 downto 0);
        uart_rx: in std_logic := '1'; 
        hex_seg: out std_logic_vector(47 downto 0);
        uart_tx: out std_logic;
        rd    : out std_logic_vector(31 downto 0);
        gpio_out   : out std_logic_vector(31 downto 0);
        irq   : out std_logic;
        mtip  : out std_logic;
        gpio_oe:out std_logic_vector(31 downto 0)
    );
end entity mmio;

architecture synth of mmio is
    signal sel_irq   : std_logic := '0';

    signal irq_rd : std_logic_vector(31 downto 0) := (others => '0');

    signal in_range  : std_logic                     := '0';
    signal sel_timer : std_logic                     := '0';
    signal sel_gpio  : std_logic                     := '0';
    signal sel_uart: std_logic := '0';
    signal gpio_rd   : std_logic_vector(31 downto 0) := (others => '0');
    signal timer_rd  : std_logic_vector(31 downto 0) := (others => '0');
    signal uart_rd: std_logic_vector(31 downto 0) := (others => '0');
    signal uart_rx_irq: std_logic := '0';
    signal gpio_irq: std_logic := '0';
    signal sel_hex: std_logic := '0';
    signal hex_rd: std_logic_vector(31 downto 0) := (others => '0');
begin
    in_range <= '1' when unsigned(addr(30 downto 12)) = 0 else -- I/O window 0x80000000..0x8000000F
                '0';
    sel_gpio <= '1' when in_range = '1' and addr(11 downto 8) = "0000" else '0';

    sel_irq <= '1' when in_range = '1' and addr(11 downto 8) = "0100" else -- 0x8000000C: irq control/status
               '0';
    sel_timer <= '1' when in_range = '1' and addr(11 downto 8) = "0011" else '0';

    sel_uart <= '1' when in_range = '1' and addr(11 downto 8) = "0010" else '0';

        sel_hex <= '1' when in_range = '1' and addr(11 downto 8) = "0001" else '0';


        gpio_inst : entity work.gpio
            port map(
                clk      => clk,
                rst      => rst,
                sel      => sel_gpio,
                we       => we,
                reg      => addr(7 downto 2),
                wd       => wd,
                be       => be,
                gpio_in  => gpio_in,
                rd       => gpio_rd,
                gpio_out => gpio_out,
                gpio_oe  => gpio_oe,
                irq => gpio_irq
            );
        


    irqc_inst : entity work.irqc
        port map(
            clk => clk,
            rst => rst,
            sel => sel_irq,
            we  => we,
            reg => addr(7 downto 2),
            wd  => wd,
            be  => be,
            gpio_irq => gpio_irq,
            rx_irq => uart_rx_irq,
            rd  => irq_rd,
            irq => irq
        );

    timer_inst : entity work.timer
        port map(
            clk  => clk,
            rst  => rst,
            sel  => sel_timer,
            we   => we,
            reg  => addr(7 downto 2),
            wd   => wd,
            be   => be,
            rd   => timer_rd,
            mtip => mtip
        );


        uart_inst : entity work.uart
         generic map(
                CLK_HZ => CLK_HZ,
                BAUD   => BAUD
         )
            port map(
                clk    => clk,
                rst    => rst,
                sel    => sel_uart,
                we     => we,
                reg    => addr(7 downto 2),
                wd     => wd,
                be     => be,
                re     => re,
                rx     => uart_rx,
                rd     => uart_rd,
                tx     => uart_tx,
                rx_irq => uart_rx_irq
            );
        hex_inst : entity work.hex
            port map(
                clk => clk,
                rst => rst,
                sel => sel_hex,
                we  => we,
                reg => addr(7 downto 2),
                wd  => wd,
                be  => be,
                rd  => hex_rd,
                seg => hex_seg
            );
        

    rd <= gpio_rd when sel_gpio = '1' else -- I/O read mux
          irq_rd when sel_irq = '1' else
          timer_rd when sel_timer = '1' else
          uart_rd when sel_uart = '1' else
          hex_rd when sel_hex = '1' else
          (others => '0');
end architecture synth;
