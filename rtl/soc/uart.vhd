library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart is
    generic(
        CLK_HZ : positive := 40_000_000;
        BAUD   : positive := 115_200
    );
    port(
        clk    : in  std_logic;
        rst    : in  std_logic;
        sel    : in  std_logic;
        we     : in  std_logic;
        reg    : in  std_logic_vector(5 downto 0);
        wd     : in  std_logic_vector(31 downto 0);
        be     : in  std_logic_vector(3 downto 0);
        re     : in  std_logic;
        rx     : in  std_logic;
        rd     : out std_logic_vector(31 downto 0);
        tx     : out std_logic;
        rx_irq : out std_logic
    );
end entity uart;

architecture synth of uart is
    constant DIV_RESET : natural                      := (CLK_HZ + BAUD / 2) / BAUD;
    signal   div       : unsigned(15 downto 0)        := to_unsigned(DIV_RESET, 16);
    signal   shreg     : std_logic_vector(9 downto 0) := (others => '1');
    signal   cnt       : unsigned(15 downto 0)        := (others => '0');
    signal   nbit      : unsigned(3 downto 0)         := (others => '0');
    signal   busy      : std_logic                    := '0';
    signal   wr        : std_logic                    := '0';

    type rx_state_t is (Sleep, Start, Data, Stop);

    signal rx_m    : std_logic             := '1';
    signal rx_s    : std_logic             := '1';
    signal rx_prev : std_logic             := '1';
    signal rstate  : rx_state_t            := Sleep;
    signal rcnt    : unsigned(15 downto 0) := (others => '0');
    signal rbit    : integer range 0 to 7  := 0;

    signal rsh    : std_logic_vector(7 downto 0) := (others => '0');
    signal rxdata : std_logic_vector(7 downto 0) := (others => '0');

    signal rx_valid : std_logic := '0';
    signal ovr      : std_logic := '0';
    signal ferr     : std_logic := '0';
    signal rd_rx    : std_logic := '0';

begin
    wr <= sel and we;
    tx <= shreg(0);
    rd <= (31 downto 4 => '0') & ferr & ovr & rx_valid & busy when reg = "000001" else
          std_logic_vector(x"0000" & div) when reg = "000011" else
          std_logic_vector(x"000000" & rxdata) when reg = "000010" else
          (others => '0');

    rd_rx  <= '1' when sel = '1' and re = '1' and reg = "000010" else '0';
    rx_irq <= rx_valid;

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                div   <= to_unsigned(DIV_RESET, 16);
                shreg <= (others => '1');
                busy  <= '0';
                cnt   <= (others => '0');
                nbit  <= (others => '0');

            else

                if wr = '1' and reg = "000011" then
                    if be(0) = '1' then
                        div(7 downto 0) <= unsigned(wd(7 downto 0));
                    end if;

                    if be(1) = '1' then
                        div(15 downto 8) <= unsigned(wd(15 downto 8));
                    end if;
                end if;

                if busy = '0' then

                    if wr = '1' and reg = "000000" and be(0) = '1' then
                        shreg <= '1' & wd(7 downto 0) & '0';
                        busy  <= '1';
                        cnt   <= (others => '0');
                        nbit  <= (others => '0');
                    end if;

                elsif busy = '1' then
                    if cnt = div - 1 then
                        cnt <= (others => '0');

                        if nbit = 9 then
                            busy  <= '0';
                            shreg <= (others => '1');
                        else
                            nbit  <= nbit + 1;
                            shreg <= '1' & shreg(9 downto 1);
                        end if;
                    else
                        cnt <= cnt + 1;

                    end if;

                end if;
            end if;
        end if;
    end process;

    process(clk)
    begin
        if rising_edge(clk) then

            if rst = '1' then

                rx_m     <= '1';
                rx_s     <= '1';
                rx_prev  <= '1';
                rstate   <= Sleep;
                rcnt     <= (others => '0');
                rbit     <= 0;
                rsh      <= (others => '0');
                rxdata   <= (others => '0');
                rx_valid <= '0';
                ferr     <= '0';
                ovr      <= '0';
            else
                rx_m    <= rx;
                rx_s    <= rx_m;
                rx_prev <= rx_s;

                if rd_rx = '1' then
                    rx_valid <= '0';
                    ovr      <= '0';
                    ferr     <= '0';

                end if;

                case rstate is
                    when Sleep =>
                        if rx_prev = '1' and rx_s = '0' then

                            rstate <= Start;
                            rcnt   <= (others => '0');
                        end if;

                    when Start =>
                        if rcnt = div / 2 - 1 then
                            rcnt <= (others => '0');
                            if rx_s = '0' then
                                rstate <= Data;
                                rbit   <= 0;
                            else
                                rstate <= Sleep;
                            end if;
                        else
                            rcnt <= rcnt + 1;
                        end if;

                    when Data =>
                        if rcnt = div - 1 then
                            rcnt <= (others => '0');
                            rsh  <= rx_s & rsh(7 downto 1);
                            if rbit = 7 then
                                rstate <= Stop;
                            else
                                rbit <= rbit + 1;
                            end if;
                        else
                            rcnt <= rcnt + 1;
                        end if;
                    when Stop =>
                        if rcnt = div - 1 then
                            rcnt   <= (others => '0');
                            rstate <= Sleep;
                            if rx_s = '1' then
                                if rx_valid = '1' and rd_rx = '0' then
                                    ovr <= '1';
                                else
                                    rxdata   <= rsh;
                                    rx_valid <= '1';
                                end if;
                            else
                                ferr <= '1';
                            end if;

                        else
                            rcnt <= rcnt + 1;
                        end if;

                end case;
            end if;

        end if;
    end process;

end architecture synth;
