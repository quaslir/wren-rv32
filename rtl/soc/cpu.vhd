library ieee;
use ieee.std_logic_1164.all;
entity cpu is
    generic(
        INIT_FILE : string                        := "sw/main.hex";
        MEM_DEPTH : positive                      := 6000;
        CLK_HZ    : positive                      := 40_000_000;
        BAUD      : positive                      := 115_200;
        RESET_PC  : std_logic_vector(31 downto 0) := (others => '0');
        BOOT_FILE: string := "sw/main.hex";
        ROM_DEPTH: positive := 256

    );
    port(
        clk     : in  std_logic;
        rst     : in  std_logic;
        btn     : in  std_logic;        -- push button (irq source)
        result  : out std_logic_vector(31 downto 0); -- debug: ALU result
        gpio_in : in std_logic_vector(31 downto 0) := (others => '0');
        gpio_out : out std_logic_vector(31 downto 0) := (others => '0');
        uart_rx : in  std_logic                    := '1';
        uart_tx : out std_logic;
        gpio_oe: out std_logic_vector(31 downto 0)
    );
end entity cpu;

architecture synth of cpu is
    signal instr      : std_logic_vector(31 downto 0) := (others => '0');
    signal illegal    : std_logic                     := '0';
    signal alu_result : std_logic_vector(31 downto 0) := (others => '0');
    signal pc         : std_logic_vector(31 downto 0) := (others => '0');
    signal ram_we     : std_logic                     := '0';
    signal write_data : std_logic_vector(31 downto 0) := (others => '0');
    signal ram_rd     : std_logic_vector(31 downto 0) := (others => '0');
    signal be         : std_logic_vector(3 downto 0)  := (others => '0');
    signal out_open   : std_logic                     := '0'; -- misaligned flag (unused)
    signal mem_write  : std_logic                     := '0';
    signal read_data  : std_logic_vector(31 downto 0) := (others => '0');
    signal io_rd      : std_logic_vector(31 downto 0) := (others => '0');
    signal io_we      : std_logic                     := '0';
    signal irq        : std_logic                     := '0';
    signal mtip       : std_logic                     := '0';
    signal imem_addr  : std_logic_vector(31 downto 0) := (others => '0');
    signal io_rd_w    : std_logic_vector(31 downto 0) := (others => '0');
    signal is_io_w    : std_logic                     := '0';
    signal io_re      : std_logic                     := '0';
    signal mem_read   : std_logic                     := '0';
    signal rom_rd: std_logic_vector(31 downto 0) := (others => '0');
    signal rom_instr: std_logic_vector(31 downto 0) := (others => '0');
    signal ram_instr: std_logic_vector(31 downto 0) := (others => '0');
    signal is_rom_f: std_logic := '0';
    signal is_rom_w: std_logic := '0';
    signal ecall: std_logic := '0';
begin

    process(clk)
    begin
        if rising_edge(clk) then
            io_rd_w <= io_rd;
            is_io_w <= alu_result(31);
            is_rom_f <= imem_addr(30);
            is_rom_w <= alu_result(30);
        end if;
    end process;

    CORE : entity work.core             -- RISC-V core
        generic map(
            RESET_PC => RESET_PC
        )
        port map(
            clk        => clk,
            rst        => rst,
            instr      => instr,
            read_data  => read_data,
            irq        => irq,
            mtip       => mtip,
            imem_addr  => imem_addr,
            illegal    => illegal,
            alu_result => alu_result,
            pc         => pc,
            mem_write  => mem_write,
            write_data => write_data,
            be         => be,
            misaligned => out_open,
            mem_read   => mem_read,
            ecall => ecall
        );

    MEM : entity work.ram               -- shared instruction/data memory
        generic map(
            DEPTH     => MEM_DEPTH,
            INIT_FILE => INIT_FILE
        )
        port map(
            clk    => clk,
            we     => ram_we,
            addr   => alu_result,       -- data port address
            addr_a => imem_addr,        -- instruction port address
            wd     => write_data,
            be     => be,
            rd     => ram_rd,
            rd_a   => ram_instr
        );


        BOOT_ROM : entity work.ram
            generic map(
                DEPTH     => ROM_DEPTH,
                INIT_FILE => BOOT_FILE
            )
            port map(
                clk    => clk,
                we     => '0',
                addr   => "00" & alu_result(29 downto 0),
                addr_a => "00" & imem_addr(29 downto 0),
                wd     => (others => '0'),
                be     => be,
                rd     => rom_rd,
                rd_a   => rom_instr
            );
        




    mmio_inst : entity work.mmio
        generic map(
            CLK_HZ => CLK_HZ,
            BAUD   => BAUD
        )
        port map(
            clk     => clk,
            rst     => rst,
            we      => io_we,
            re      => io_re,
            addr    => alu_result,
            wd      => write_data,
            be      => be,
            gpio_in   => gpio_in,
            btn     => btn,
            uart_rx => uart_rx,
            uart_tx => uart_tx,
            rd      => io_rd,
            gpio_oe     => gpio_oe,
            gpio_out     => gpio_out,
            irq     => irq,
            mtip    => mtip
        );

    ram_we    <= mem_write and not alu_result(31); -- addr bit 31 = 0 -> RAM
    io_we     <= mem_write and alu_result(31); -- addr bit 31 = 1 -> I/O
    read_data <= io_rd_w when is_io_w = '1' else 
        rom_rd when is_rom_w = '1' else
        ram_rd; -- read from I/O or RAM
    result    <= alu_result;
    io_re     <= mem_read and alu_result(31);
    instr <= rom_instr when is_rom_f = '1' else ram_instr;
end architecture synth;
