library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity datapath is
        generic
        (
            RESET_PC: std_logic_vector(31 downto 0) := (others => '0')
        );
    port(
        clk          : in  std_logic;
        rst          : in  std_logic;
        pc_src       : in  std_logic_vector(1 downto 0);
        alu_src      : in  std_logic;
        reg_write    : in  std_logic;
        imm_src      : in  std_logic_vector(2 downto 0);
        alu_op       : in  std_logic_vector(3 downto 0);
        instr_f      : in  std_logic_vector(31 downto 0);
        result_src   : in  std_logic_vector(2 downto 0);
        read_data    : in  std_logic_vector(31 downto 0);
        jalr         : in  std_logic;
        alu_src_a    : in  std_logic;
        csr_we       : in  std_logic;
        mret         : in  std_logic;
        irq          : in  std_logic;
        forward_a_e  : in  std_logic_vector(1 downto 0);
        forward_b_e  : in  std_logic_vector(1 downto 0);
        stall_f      : in  std_logic;
        stall_d      : in  std_logic;
        flush_d      : in  std_logic;
        valid_e      : in  std_logic;
        funct3_e     : in  std_logic_vector(2 downto 0);
        result_src_m : in  std_logic_vector(2 downto 0);
        mtip         : in  std_logic;
        ecall: in std_logic;
        imem_addr    : out std_logic_vector(31 downto 0);
        alu_result   : out std_logic_vector(31 downto 0);
        alu_result_e : out std_logic_vector(31 downto 0);
        instr_d      : out std_logic_vector(31 downto 0);
        zero         : out std_logic;
        pc           : out std_logic_vector(31 downto 0);
        write_data   : out std_logic_vector(31 downto 0);
        take_irq     : out std_logic;
        rs1_d        : out std_logic_vector(4 downto 0);
        rs2_d        : out std_logic_vector(4 downto 0);
        rs1_e        : out std_logic_vector(4 downto 0);
        rs2_e        : out std_logic_vector(4 downto 0);
        rd_e         : out std_logic_vector(4 downto 0);
        rd_m         : out std_logic_vector(4 downto 0);
        rd_w         : out std_logic_vector(4 downto 0);
        valid_d      : out std_logic
    );
end entity datapath;

architecture synth of datapath is
    constant PC_STEP     : std_logic_vector(31 downto 0) := x"00000004"; -- PC increment
    signal   pc_target   : std_logic_vector(31 downto 0) := (others => '0');
    signal   pc_plus4    : std_logic_vector(31 downto 0) := (others => '0');
    signal   pc_next     : std_logic_vector(31 downto 0) := (others => '0');
    signal   imm_ext     : std_logic_vector(31 downto 0) := (others => '0');
    signal   instr_d_int : std_logic_vector(31 downto 0) := (others => '0');

    signal rd1   : std_logic_vector(31 downto 0) := (others => '0');
    signal rd2   : std_logic_vector(31 downto 0) := (others => '0');
    signal mux_y : std_logic_vector(31 downto 0) := (others => '0');

    alias rs2  : std_logic_vector(4 downto 0) is instr_d_int(24 downto 20); -- source register 2
    alias rs1  : std_logic_vector(4 downto 0) is instr_d_int(19 downto 15); -- source register 1s
    alias rd_d : std_logic_vector(4 downto 0) is instr_d_int(11 downto 7);

    signal pc_int         : std_logic_vector(31 downto 0) := (others => '0');
    signal alu_result_int : std_logic_vector(31 downto 0) := (others => '0');
    signal target_base    : std_logic_vector(31 downto 0) := (others => '0'); -- base for branch/jump target
    signal target_sum     : std_logic_vector(31 downto 0) := (others => '0');
    signal src_a          : std_logic_vector(31 downto 0) := (others => '0');

    signal rdata   : std_logic_vector(31 downto 0) := (others => '0'); -- CSR read data
    signal mtvec   : std_logic_vector(31 downto 0) := (others => '0');
    signal mepc    : std_logic_vector(31 downto 0) := (others => '0');
    signal uimm    : std_logic_vector(31 downto 0) := (others => '0'); -- zero-extended 5-bit CSR immediate
    signal csr_src : std_logic_vector(31 downto 0) := (others => '0'); -- CSR operand: rs1 or uimm

    signal pc_int_d    : std_logic_vector(31 downto 0) := (others => '0');
    signal pc_plus4_d  : std_logic_vector(31 downto 0) := (others => '0');
    signal valid_d_int : std_logic_vector(0 downto 0)  := (others => '0');

    signal rd1_e : std_logic_vector(31 downto 0) := (others => '0');
    signal rd2_e : std_logic_vector(31 downto 0) := (others => '0');

    signal pc_e       : std_logic_vector(31 downto 0) := (others => '0');
    signal pc_plus4_e : std_logic_vector(31 downto 0) := (others => '0');

    signal imm_e : std_logic_vector(31 downto 0) := (others => '0');

    signal ex_result_e : std_logic_vector(31 downto 0) := (others => '0');

    signal alu_result_m : std_logic_vector(31 downto 0) := (others => '0');
    signal write_data_m : std_logic_vector(31 downto 0) := (others => '0');
    signal ex_result_m  : std_logic_vector(31 downto 0) := (others => '0');
    signal load_m       : std_logic                     := '0';

    signal result_w : std_logic_vector(31 downto 0) := (others => '0');

    signal fwd_a_e : std_logic_vector(31 downto 0) := (others => '0');
    signal fwd_b_e : std_logic_vector(31 downto 0) := (others => '0');

    signal rd_e_raw : std_logic_vector(4 downto 0) := (others => '0');
    signal rd_m_raw : std_logic_vector(4 downto 0) := (others => '0');
    signal rd_w_raw : std_logic_vector(4 downto 0) := (others => '0');

    signal rs1_e_raw : std_logic_vector(4 downto 0) := (others => '0');

    signal load_w: std_logic := '0';

    signal ex_result_w: std_logic_vector(31 downto 0) := (others => '0');

    signal stall_d_inv: std_logic := '0';
    signal stall_f_inv: std_logic := '0';
begin

    if_id_instr : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => not stall_d,
            clr => flush_d,
            d   => instr_f,
            q   => instr_d_int
        );

    if_id_pc : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => stall_d_inv,
            clr => '0',
            d   => pc_int,
            q   => pc_int_d
        );

    if_id_pc4 : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => stall_d_inv,
            clr => '0',
            d   => pc_plus4,
            q   => pc_plus4_d
        );

    if_id_valid : entity work.pipe_reg
        generic map(
            WIDTH => 1
        )
        port map(
            clk => clk,
            rst => rst,
            en  => stall_d_inv,
            clr => flush_d,
            d   => "1",
            q   => valid_d_int
        );

    id_ex_rd1 : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => rd1,
            q   => rd1_e
        );

    id_ex_rd2 : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => rd2,
            q   => rd2_e
        );

    id_ex_pc : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => pc_int_d,
            q   => pc_e
        );

    id_ex_pc4 : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => pc_plus4_d,
            q   => pc_plus4_e
        );

    id_ex_imm : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => imm_ext,
            q   => imm_e
        );

    id_ex_rs1 : entity work.pipe_reg
        generic map(
            WIDTH => 5
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => rs1,
            q   => rs1_e_raw
        );

    id_ex_rs2 : entity work.pipe_reg
        generic map(
            WIDTH => 5
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => rs2,
            q   => rs2_e
        );

    id_ex_rd : entity work.pipe_reg
        generic map(
            WIDTH => 5
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => rd_d,
            q   => rd_e_raw
        );



    mem_wb_load : entity work.pipe_reg
        generic map(
            WIDTH => 1
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d(0)   => load_m,
            q(0)   => load_w
        );
    


    mem_wb_res : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => ex_result_m,
            q   => ex_result_w
        );

    mem_wb_rd : entity work.pipe_reg
        generic map(
            WIDTH => 5
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => rd_m_raw,
            q   => rd_w_raw
        );



    ex_mem_alu : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => alu_result_int,
            q   => alu_result_m
        );
    ex_mem_write_data : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => fwd_b_e,
            q   => write_data_m
        );

    ex_mem_rd : entity work.pipe_reg
        generic map(
            WIDTH => 5
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => rd_e_raw,
            q   => rd_m_raw
        );

    ex_mem_res : entity work.pipe_reg
        generic map(
            WIDTH => 32
        )
        port map(
            clk => clk,
            rst => rst,
            en  => '1',
            clr => '0',
            d   => ex_result_e,
            q   => ex_result_m
        );

    result_w_mux2 : entity work.mux2
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => ex_result_w,
            d1  => read_data,
            sel => load_w,
            y   => result_w
        );

    forward_a_mux : entity work.mux4
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => rd1_e,
            d1  => result_w,
            d2  => ex_result_m,
            d3  => (others => '0'),
            sel => forward_a_e,
            y   => fwd_a_e
        );

    forward_b_mux : entity work.mux4
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => rd2_e,
            d1  => result_w,
            d2  => ex_result_m,
            d3  => (others => '0'),
            sel => forward_b_e,
            y   => fwd_b_e
        );

    alu_inst : entity work.alu          -- main ALU
        port map(
            a           => src_a,
            b           => mux_y,
            alu_control => alu_op,
            result      => alu_result_int,
            zero        => zero
        );

    adder_inst : entity work.adder      -- pc + 4
        generic map(
            WIDTH => 32
        )
        port map(
            a => pc_int,
            b => PC_STEP,
            y => pc_plus4
        );

    pc_reg_inst : entity work.pc_reg    -- program counter register
        generic map(
            RESET_PC => RESET_PC 
        )
        port map(
            clk     => clk,
            rst     => rst,
            en      => stall_f_inv,
            next_pc => pc_next,
            pc      => pc_int
        );
    target_base_mux : entity work.mux2  -- pc for branch/jal, rs1 for jalr
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => pc_e,
            d1  => fwd_a_e,
            sel => jalr,
            y   => target_base
        );

    PCTarget : entity work.adder        -- target = base + imm
        generic map(
            WIDTH => 32
        )
        port map(
            a => target_base,
            b => imm_e,
            y => target_sum
        );
    PCMux : entity work.mux4            -- next pc: pc+4 / target / mtvec / mepc
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => pc_plus4,
            d1  => pc_target,
            d2  => mtvec,
            d3  => mepc,
            sel => pc_src,
            y   => pc_next
        );

    mux2_inst : entity work.mux2        -- ALU B: rs2 or immediate
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => fwd_b_e,
            d1  => imm_e,
            sel => alu_src,
            y   => mux_y
        );

    regfile_inst : entity work.regfile  -- 32 x 32-bit registers
        port map(
            clk => clk,
            we  => reg_write,
            ra1 => rs1,
            ra2 => rs2,
            wa  => rd_w_raw,
            wd  => result_w,
            rd1 => rd1,
            rd2 => rd2
        );

    extend_inst : entity work.extend    -- immediate generator
        port map(
            instr   => instr_d_int,
            imm_src => imm_src,
            imm_ext => imm_ext
        );

    ResultMux : entity work.mux8        -- writeback: alu / mem / pc+4 / imm / csr
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => alu_result_int,
            d1  => (others => '0'),
            d2  => pc_plus4_e,
            d3  => imm_e,
            d4  => rdata,
            d5  => (others => '0'),
            d6  => (others => '0'),
            d7  => (others => '0'),
            sel => result_src,
            y   => ex_result_e
        );

    srca_mux : entity work.mux2         -- ALU A: rs1 or pc (auipc)
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => fwd_a_e,
            d1  => pc_e,
            sel => alu_src_a,
            y   => src_a
        );

    csr_src_mux2 : entity work.mux2     -- funct3 bit 2 selects immediate form
        generic map(
            WIDTH => 32
        )
        port map(
            d0  => fwd_a_e,
            d1  => uimm,
            sel => funct3_e(2),
            y   => csr_src
        );

    csr_inst : entity work.csr          -- machine CSRs and interrupt logic
        port map(
            clk      => clk,
            rst      => rst,
            we       => csr_we,
            addr     => imm_e(11 downto 0),
            op       => funct3_e(1 downto 0),
            src      => csr_src,
            irq      => irq and valid_e,
            mret     => mret,
            mtip     => mtip and valid_e,
            pc       => pc_e,
            ecall => ecall,
            rdata    => rdata,
            mtvec    => mtvec,
            mepc     => mepc,
            take_irq => take_irq
        );

    instr_d      <= instr_d_int;
    uimm         <= (31 downto 5 => '0') & rs1_e_raw; -- uimm from rs1 field
    write_data   <= write_data_m;       -- store data = rs2
    pc           <= pc_int;
    alu_result   <= alu_result_m;
    pc_target    <= target_sum(31 downto 1) & '0'; -- clear bit 0 (jalr rule)
    alu_result_e <= alu_result_int;
    load_m       <= '1' when result_src_m = "001" else '0';

    rs1_d     <= rs1;
    rs2_d     <= rs2;
    rd_e      <= rd_e_raw;
    rd_m      <= rd_m_raw;
    rd_w      <= rd_w_raw;
    rs1_e     <= rs1_e_raw;
    valid_d   <= valid_d_int(0);
    imem_addr <=  RESET_PC when rst = '1' else
        pc_next when stall_f = '0' else 
        pc_int;

stall_f_inv <= not stall_f;
stall_d_inv <= not stall_d;
end architecture synth;
