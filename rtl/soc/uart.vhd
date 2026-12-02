library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart is
    port(
        clk : in std_logic;
        rst : in std_logic;
        sel: in std_logic;
        we: in std_logic;
        reg: in std_logic_vector(5 downto 0);
        wd: in std_logic_vector(31 downto 0);
        be: in std_logic_vector(3 downto 0);
        re: in std_logic; 
        rx: in std_logic;
        rd: out std_logic_vector(31 downto 0);
        tx: out std_logic;
        rx_irq: out std_logic
    );
end entity uart;


architecture synth of uart is
signal div: unsigned(15 downto 0) := to_unsigned(434, 16);
signal shreg: std_logic_vector(9 downto 0) := (others => '1');
signal cnt: unsigned(15 downto 0) := (others => '0');
signal nbit: unsigned(3 downto 0) := (others => '0');
signal busy: std_logic := '0';
signal wr: std_logic := '0';    
begin
    wr <= sel and we;
    tx <= shreg(0);
    rx_irq <= '0';
    rd <= (31 downto 1 => '0') & busy when reg = "000001" else
       std_logic_vector(x"0000" & div) when reg = "000011" else
       (others => '0');


    process(clk) begin
        if rising_edge(clk) then
            if rst = '1' then
                div <= to_unsigned(434, 16);
                shreg <= (others => '1');
                busy <= '0';
                cnt <= (others => '0');
                nbit <= (others => '0');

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
                    shreg <= '1' & wd(7 downto 0)  & '0';
                    busy <= '1';
                    cnt <= (others => '0');
                    nbit <= (others => '0');
                   end if;

                elsif busy = '1' then
                    if cnt = div - 1 then
                        cnt <= (others => '0');

                        if nbit = 9 then
                            busy <= '0';
                            shreg <= (others => '1');
                        else 
                            nbit <= nbit + 1;
                            shreg <= '1' & shreg(9 downto 1);
                    end if;
                    else cnt <= cnt + 1;
                
                end if;


            end if;
        end if;
        end if;
    end process;
end architecture synth;
