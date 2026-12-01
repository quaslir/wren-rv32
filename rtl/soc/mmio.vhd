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

    signal sel_mtime_lo    : std_logic := '0';
    signal sel_mtime_hi    : std_logic := '0';
    signal sel_mtimecmp_lo : std_logic := '0';
    signal sel_mtimecmp_hi : std_logic := '1';

    signal irq_rd : std_logic_vector(31 downto 0) := (others => '0');

    signal in_range : std_logic                     := '0';
    signal mtime    : unsigned(63 downto 0);
    signal mtimecmp : unsigned(63 downto 0);
    signal sel_gpio : std_logic                     := '0';
    signal gpio_rd  : std_logic_vector(31 downto 0) := (others => '0');
    signal hex_rd   : std_logic_vector(31 downto 0) := (others => '0');
    function write_timer_reg(value : std_logic_vector(31 downto 0); wd : std_logic_vector(31 downto 0); be : std_logic_vector(3 downto 0))
    return std_logic_vector is
        variable result : std_logic_vector(31 downto 0) := value;
    begin

        for i in 0 to 3 loop
            if (be(i) = '1') then
                result(i * 8 + 7 downto i * 8) := wd(i * 8 + 7 downto i * 8);
            end if;
        end loop;

        return result;
    end function write_timer_reg;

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

    sel_mtime_lo    <= '1' when in_range = '1' and addr(4 downto 2) = "100" else '0';
    sel_mtime_hi    <= '1' when in_range = '1' and addr(4 downto 2) = "101" else '0';
    sel_mtimecmp_lo <= '1' when in_range = '1' and addr(4 downto 2) = "110" else '0';
    sel_mtimecmp_hi <= '1' when in_range = '1' and addr(4 downto 2) = "111" else '0';

    process(clk)                        -- LED / hex registers
    begin
        if rising_edge(clk) then
            if rst = '1' then
                mtime    <= (others => '0');
                mtimecmp <= (others => '1');
            else
                if we = '0' or (sel_mtime_lo = '0' and sel_mtime_hi = '0') then
                    mtime <= mtime + 1;
                end if;
                if we = '1' then

                    if sel_mtime_lo = '1' then
                        mtime(31 downto 0) <= unsigned(write_timer_reg(std_logic_vector(mtime(31 downto 0)), wd, be));
                    end if;

                    if sel_mtime_hi = '1' then
                        mtime(63 downto 32) <= unsigned(write_timer_reg(std_logic_vector(mtime(63 downto 32)), wd, be));
                    end if;

                    if sel_mtimecmp_lo = '1' then
                        mtimecmp(31 downto 0) <= unsigned(write_timer_reg(std_logic_vector(mtimecmp(31 downto 0)), wd, be));
                    end if;

                    if sel_mtimecmp_hi = '1' then
                        mtimecmp(63 downto 32) <= unsigned(write_timer_reg(std_logic_vector(mtimecmp(63 downto 32)), wd, be));
                    end if;

                end if;
            end if;
        end if;
    end process;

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

    rd <= gpio_rd when sel_gpio = '1' else -- I/O read mux
          hex_rd when sel_hex = '1' else
          irq_rd when sel_irq = '1' else
          std_logic_vector(mtime(31 downto 0)) when sel_mtime_lo = '1' else
          std_logic_vector(mtime(63 downto 32)) when sel_mtime_hi = '1' else
          std_logic_vector(mtimecmp(31 downto 0)) when sel_mtimecmp_lo = '1' else
          std_logic_vector(mtimecmp(63 downto 32)) when sel_mtimecmp_hi = '1' else
          (others => '0');
    mtip     <= '1' when mtime >= mtimecmp else '0';
    sel_gpio <= sel_led or sel_sw_in;
end architecture synth;
