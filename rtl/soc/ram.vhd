library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;
use ieee.math_real.all;

entity ram is
    generic(
        DEPTH     : positive := 64;
        INIT_FILE : string   := "sw/fixtures/main.hex"
    );
    port(
        clk    : in  std_logic;
        we     : in  std_logic;
        addr   : in  std_logic_vector(31 downto 0);
        addr_a : in  std_logic_vector(31 downto 0);
        wd     : in  std_logic_vector(31 downto 0);
        be     : in  std_logic_vector(3 downto 0);
        rd     : out std_logic_vector(31 downto 0);
        rd_a   : out std_logic_vector(31 downto 0)
    );
end entity ram;

architecture synth of ram is
    type ram_t is array (integer range 0 to DEPTH - 1) of std_logic_vector(31 downto 0);
    type lane_t is array (0 to DEPTH - 1) of std_logic_vector(7 downto 0);
    constant ADDR_BITS: natural:= natural(ceil(log2(real(DEPTH))));

    


    impure function readfile(filename : string) -- load initial memory from hex file
    return ram_t is
        file     instr_file   : text open read_mode is filename;
        variable line_buffer  : line;
        variable word         : std_logic_vector(31 downto 0) := (others => '0');
        variable instructions : ram_t                         := (others => x"00000000");
        variable index        : integer                       := 0;

    begin

        for i in 0 to 4 * DEPTH - 1 loop -- one hex word per line
            if endfile(instr_file) then
                exit;
            end if;
            if index = DEPTH then
                exit;
            end if;
            readline(instr_file, line_buffer);
            if line_buffer'length /= 0 then -- skip empty lines
                hread(line_buffer, word);
                instructions(index) := word;
                index               := index + 1;
            end if;
        end loop;

        return instructions;
    end function readfile;

        impure function load_init(filename: string)
        return ram_t is
            
    begin
        if filename = "" then
            return (others => (others => '0'));
        end if;

        return readfile(filename);

    end function load_init;


    function lane_init(words: ram_t; k : natural)
        return lane_t is
            variable result : lane_t := (others => (others => '0'));
            
    begin
        for i in 0 to DEPTH - 1 loop
            result(i) := words(i)(8 * k + 7 downto 8 * k);
        end loop;
        
        return result;
    end function lane_init;
    

    constant INIT_WORDS : ram_t := load_init(INIT_FILE);

    signal lane0: lane_t := lane_init(INIT_WORDS, 0);
    signal lane1: lane_t := lane_init(INIT_WORDS, 1);
    signal lane2: lane_t := lane_init(INIT_WORDS, 2);
    signal lane3: lane_t := lane_init(INIT_WORDS, 3);

    signal index  : integer range 0 to DEPTH - 1 := 0;
    signal index2 : integer range 0 to DEPTH - 1 := 0;
    signal ok_a: std_logic := '0';
    signal ok_b: std_logic := '0';
    signal q_b: std_logic_vector(31 downto 0) := (others => '0');
    signal q_a: std_logic_vector(31 downto 0) := (others => '0');
    signal in_b: std_logic := '0';
    signal in_a: std_logic := '0';
    
begin
    index  <= to_integer(unsigned(addr(ADDR_BITS + 1 downto 2))); -- word index for data port
    index2 <= to_integer(unsigned(addr_a(ADDR_BITS + 1 downto 2))); -- word index for instruction port

    process(clk)    
    begin
        if rising_edge(clk) then
            if we = '1' and in_b = '1' then -- write only inside memory range
                if be(0) = '1' then
                    lane0(index) <= wd(7 downto 0);
                end if;

                if be(1) = '1' then
                    lane1(index) <= wd(15 downto 8);
                end if;

                if be(2) = '1' then
                    lane2(index) <= wd(23 downto 16);
                end if;

                if be(3) = '1' then
                    lane3(index) <= wd(31 downto 24);
                end if;
            end if;

                q_b <= lane3(index) & lane2(index) & lane1(index) & lane0(index); 

                                q_a <= lane3(index2) & lane2(index2) & lane1(index2) & lane0(index2); 
                
               ok_b <= in_b;
               
               ok_a <= in_a;


        end if;
    end process;
in_b <= '1' when unsigned(addr(31 downto 2)) < DEPTH else '0';

in_a <= '1' when unsigned(addr_a(31 downto 2)) < DEPTH else '0';
rd <= q_b when ok_b = '1' else (others => '0');
rd_a <= q_a when ok_a = '1' else (others => '0');
end architecture synth;
