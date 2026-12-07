library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fpga_top is
    port(
        MAX10_CLK1_50 : in    std_logic;
        KEY           : in    std_logic_vector(1 downto 0);
        SW            : in    std_logic_vector(9 downto 0);
        LEDR          : out   std_logic_vector(9 downto 0);
        HEX0          : out   std_logic_vector(7 downto 0);
        HEX1          : out   std_logic_vector(7 downto 0);
        HEX2          : out   std_logic_vector(7 downto 0);
        HEX3          : out   std_logic_vector(7 downto 0);
        HEX4          : out   std_logic_vector(7 downto 0);
        HEX5          : out   std_logic_vector(7 downto 0);
        GPIO          : inout std_logic_vector(35 downto 0)
    );
end entity fpga_top;

architecture synth of fpga_top is
    signal clk40    : std_logic;
    signal locked   : std_logic;
    signal rst_req  : std_logic                     := '0';
    signal rst_s1   : std_logic                     := '1';
    signal rst_s2   : std_logic                     := '1';
    signal gpio_raw : std_logic_vector(31 downto 0) := (others => '0');
    signal gpio_s1  : std_logic_vector(31 downto 0) := (others => '0');
    signal gpio_s2  : std_logic_vector(31 downto 0) := (others => '0');
    signal gpio_out : std_logic_vector(31 downto 0) := (others => '0');
    signal gpio_oe  : std_logic_vector(31 downto 0) := (others => '0');
    signal uart_tx  : std_logic                     := '0';
    signal hex_seg  : std_logic_vector(47 downto 0) := (others => '0');
begin
    process(clk40)
    begin
        if rising_edge(clk40) then
            rst_s1  <= rst_req;
            rst_s2  <= rst_s1;
            gpio_s1 <= gpio_raw;
            gpio_s2 <= gpio_s1;
        end if;
    end process;

    cpu_inst : entity work.cpu
        generic map(
            INIT_FILE => "",
            MEM_DEPTH => 8192,
            RESET_PC  => x"40000000"
        )
        port map(
            clk      => clk40,
            rst      => rst_s2,
            gpio_in  => gpio_s2,
            gpio_out => gpio_out,
            gpio_oe  => gpio_oe,
            uart_rx  => GPIO(35),
            uart_tx  => uart_tx,
            hex_seg => hex_seg
        );

    pll_inst : entity work.pll
        port map(
            inclk0 => MAX10_CLK1_50,
            c0     => clk40,
            locked => locked
        );

    rst_req  <= '1' when KEY(0) = '0' or locked = '0' else '0';
    gpio_raw <= GPIO(10 downto 0) & KEY(1) & SW & "0000000000";

    LEDR <= gpio_out(9 downto 0);
    HEX0 <= not hex_seg(7 downto 0);
    HEX1 <= not hex_seg(15 downto 8);
    HEX2 <= not hex_seg(23 downto 16);
    HEX3 <= not hex_seg(31 downto 24);
    HEX4 <= not hex_seg(39 downto 32);
    HEX5 <= not hex_seg(47 downto 40);
    CONN : for i in 0 to 10 generate
        GPIO(i) <= gpio_out(21 + i) when gpio_oe(21 + i) = '1' else 'Z';
    end generate;

    GPIO(33 downto 11) <= (others => 'Z');
    GPIO(34)           <= uart_tx;
    GPIO(35)           <= 'Z';
end architecture synth;
