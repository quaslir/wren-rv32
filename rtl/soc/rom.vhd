library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.boot_rom_pkg.all;
entity rom is
    port(
        clk : in std_logic;
        addr: in std_logic_vector(31 downto 0);
        addr_a: in std_logic_vector(31 downto 0);
        rd: out std_logic_vector(31 downto 0);
        rd_a: out std_logic_vector(31 downto 0)
    );
end entity rom;

architecture synth of rom is
    signal index  : integer range 0 to BOOT_ROM_WORDS - 1 := 0;
    signal index2 : integer range 0 to BOOT_ROM_WORDS - 1 := 0;
    signal ok_a: std_logic := '0';
    signal ok_b: std_logic := '0';
    signal q_b: std_logic_vector(31 downto 0) := (others => '0');
    signal q_a: std_logic_vector(31 downto 0) := (others => '0');
    signal in_b: std_logic := '0';
    signal in_a: std_logic := '0';
begin
process(clk) begin
if rising_edge(clk) then
q_b <= BOOT_ROM(index);
q_a <= BOOT_ROM(index2);
ok_b <= in_b;
ok_a <= in_a;
end if;
end process;

index <= to_integer(unsigned(addr(9 downto 2)));
index2 <= to_integer(unsigned(addr_a(9 downto 2)));

in_b <= '1' when unsigned(addr(29 downto 10)) = 0 else '0';
in_a <= '1' when unsigned(addr_a(29 downto 10)) = 0 else '0';
rd <= q_b when ok_b = '1' else (others => '0');
rd_a <= q_a when ok_a = '1' else (others => '0');
end architecture synth;
