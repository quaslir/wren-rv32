library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity timer is
    port(
        clk  : in  std_logic;
        rst  : in  std_logic;
        sel  : in  std_logic;
        we   : in  std_logic;
        reg  : in  std_logic_vector(5 downto 0);
        wd   : in  std_logic_vector(31 downto 0);
        be   : in  std_logic_vector(3 downto 0);
        rd   : out std_logic_vector(31 downto 0);
        mtip : out std_logic
    );
end entity timer;

architecture synth of timer is
    signal mtime    : std_logic_vector(63 downto 0) := (others => '0');
    signal mtimecmp : std_logic_vector(63 downto 0) := (others => '1');
    signal wr: std_logic := '0';
    
    function write_timer_reg(value : std_logic_vector(31 downto 0); d : std_logic_vector(31 downto 0); mask : std_logic_vector(3 downto 0))
    return std_logic_vector is
        variable result : std_logic_vector(31 downto 0) := value;
    begin

        for i in 0 to 3 loop
            if (mask(i) = '1') then
                result(i * 8 + 7 downto i * 8) := d(i * 8 + 7 downto i * 8);
            end if;
        end loop;

        return result;
    end function write_timer_reg;
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                mtime    <= (others => '0');
                mtimecmp <= (others => '1');
            else
   
                    if wr = '1' and reg = "000000" then
                        mtime(31 downto 0) <= write_timer_reg(mtime(31 downto 0), wd, be);
                    elsif wr = '1' and reg = "000001" then
                        mtime(63 downto 32) <= write_timer_reg(mtime(63 downto 32), wd, be);

                 else 
                    mtime <= std_logic_vector(unsigned(mtime)  + 1);
                    end if;


                    if wr = '1' and reg = "000010" then
                        mtimecmp(31 downto 0) <= write_timer_reg(mtimecmp(31 downto 0), wd, be);
                    elsif wr = '1' and reg = "000011" then
                        mtimecmp(63 downto 32) <= write_timer_reg(mtimecmp(63 downto 32), wd, be);

                    end if;


                end if;
        end if;
    end process;
wr <= sel and we;
rd <= mtime(31 downto 0) when reg = "000000" else
    mtime(63 downto 32) when reg = "000001" else
    mtimecmp(31 downto 0) when reg = "000010" else
    mtimecmp(63 downto 32) when reg = "000011" else
    (others => '0');
mtip <= '1' when unsigned(mtime) >= unsigned(mtimecmp) else '0';
end architecture synth;
