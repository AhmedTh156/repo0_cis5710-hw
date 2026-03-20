`timescale 1ns / 1ns

// registers are 32 bits in RV32
`define REG_SIZE 31:0

// insns are 32 bits in RV32IM
`define INSN_SIZE 31:0

// RV opcodes are 7 bits
`define OPCODE_SIZE 6:0

`ifndef DIVIDER_STAGES
`define DIVIDER_STAGES 8
`endif

`ifndef SYNTHESIS
`include "../hw3-singlecycle/RvDisassembler.sv"
`endif
`include "../hw2b-cla/CarryLookaheadAdder.sv"
`include "../hw4-multicycle/DividerUnsignedPipelined.sv"
`include "../hw3-singlecycle/cycle_status.sv"

module Disasm #(
    byte PREFIX = "D"
) (
    input wire [31:0] insn,
    output wire [(8*32)-1:0] disasm
);
`ifndef SYNTHESIS
  // this code is only for simulation, not synthesis
  string disasm_string;
  always_comb begin
    disasm_string = rv_disasm(insn);
  end
  // HACK: get disasm_string to appear in GtkWave, which can apparently show only wire/logic. Also,
  // string needs to be reversed to render correctly.
  genvar i;
  for (i = 3; i < 32; i = i + 1) begin : gen_disasm
    assign disasm[((i+1-3)*8)-1-:8] = disasm_string[31-i];
  end
  assign disasm[255-:8] = PREFIX;
  assign disasm[247-:8] = ":";
  assign disasm[239-:8] = " ";
`endif
endmodule

module RegFile (
    input logic [4:0] rd,
    input logic [`REG_SIZE] rd_data,
    input logic [4:0] rs1,
    output logic [`REG_SIZE] rs1_data,
    input logic [4:0] rs2,
    output logic [`REG_SIZE] rs2_data,

    input logic clk,
    input logic we,
    input logic rst
);
  localparam int NumRegs = 32;
  
  logic [`REG_SIZE] regs[NumRegs];

  // WD Bypass is natively handled here using the ternary operator!
  assign rs1_data = (rs1 == 5'd0) ? 32'd0 :
                    (we && (rd == rs1)) ? rd_data : 
                    regs[rs1];

  assign rs2_data = (rs2 == 5'd0) ? 32'd0 :
                    (we && (rd == rs2)) ? rd_data : 
                    regs[rs2];

  always_ff @(posedge clk) begin
      if (rst) begin
          for (int i = 0; i < NumRegs; i++) begin
              regs[i] <= 32'd0;
          end
      end else if (we && (rd != 5'd0)) begin
          regs[rd] <= rd_data;
      end
  end
endmodule

/** state at the start of Decode stage */
typedef struct packed {
  logic [`REG_SIZE] pc;
  logic [`INSN_SIZE] insn;
  cycle_status_e cycle_status;
} stage_decode_t;

/** state at the start of Execute stage */
typedef struct packed {
  logic [`REG_SIZE] pc;
  logic [`INSN_SIZE] insn;
  cycle_status_e cycle_status;
  logic [`REG_SIZE] rs1_data; 
  logic [`REG_SIZE] rs2_data;
} stage_execute_t;

/** state at the start of Memory stage */
typedef struct packed {
  logic [`REG_SIZE] pc;
  logic [`INSN_SIZE] insn;
  cycle_status_e cycle_status;
  logic [`REG_SIZE] alu_result; 
  logic [`REG_SIZE] rs2_data;   
} stage_memory_t;

/** state at the start of Writeback stage */
typedef struct packed {
  logic [`REG_SIZE] pc;
  logic [`INSN_SIZE] insn;
  cycle_status_e cycle_status;
  logic [`REG_SIZE] alu_result; 
} stage_writeback_t;

module DatapathPipelined (
    input wire clk,
    input wire rst,
    output logic [`REG_SIZE] pc_to_imem,
    input wire [`INSN_SIZE] insn_from_imem,
    // dmem is read/write
    output logic [`REG_SIZE] addr_to_dmem,
    input wire [`REG_SIZE] load_data_from_dmem,
    output logic [`REG_SIZE] store_data_to_dmem,
    output logic [3:0] store_we_to_dmem,

    output logic halt,

    // The PC of the insn currently in Writeback. 0 if not a valid insn.
    output logic [`REG_SIZE] trace_completed_pc,
    // The bits of the insn currently in Writeback. 0 if not a valid insn.
    output logic [`INSN_SIZE] trace_completed_insn,
    // The status of the insn (or stall) currently in Writeback. See the cycle_status.sv file for valid values.
    output cycle_status_e trace_completed_cycle_status
);

  // opcodes - see section 19 of RiscV spec
  localparam bit [`OPCODE_SIZE] OpcodeLoad = 7'b00_000_11;
  localparam bit [`OPCODE_SIZE] OpcodeStore = 7'b01_000_11;
  localparam bit [`OPCODE_SIZE] OpcodeBranch = 7'b11_000_11;
  localparam bit [`OPCODE_SIZE] OpcodeJalr = 7'b11_001_11;
  localparam bit [`OPCODE_SIZE] OpcodeJal = 7'b11_011_11;
  localparam bit [`OPCODE_SIZE] OpcodeRegImm = 7'b00_100_11;
  localparam bit [`OPCODE_SIZE] OpcodeRegReg = 7'b01_100_11;
  localparam bit [`OPCODE_SIZE] OpcodeAuipc = 7'b00_101_11;
  localparam bit [`OPCODE_SIZE] OpcodeLui = 7'b01_101_11;

  // cycle counter, not really part of any stage but useful for orienting within GtkWave
  logic [`REG_SIZE] cycles_current;
  always_ff @(posedge clk) begin
    if (rst) begin
      cycles_current <= 0;
    end else begin
      cycles_current <= cycles_current + 1;
    end
  end

  // Wires to pass branch decisions back to the Fetch/Decode stages
  logic branch_taken;
  logic [`REG_SIZE] branch_target;

  /***************/
  /* FETCH STAGE */
  /***************/

  logic [`REG_SIZE] f_pc_current;
  wire [`REG_SIZE] f_insn;
  cycle_status_e f_cycle_status;

  // program counter
  always_ff @(posedge clk) begin
    if (rst) begin
      f_pc_current <= 32'd0; 
      f_cycle_status <= CYCLE_NO_STALL;
    end else if (branch_taken) begin
      f_pc_current <= branch_target; 
      f_cycle_status <= CYCLE_NO_STALL;
    end else begin
      f_pc_current <= f_pc_current + 4;
      f_cycle_status <= CYCLE_NO_STALL;
    end
  end
  
  // send PC to imem
  assign pc_to_imem = f_pc_current;
  assign f_insn = insn_from_imem;

  wire [255:0] f_disasm;
  Disasm #(
      .PREFIX("F")
  ) disasm_0fetch (
      .insn  (f_insn),
      .disasm(f_disasm)
  );

  /****************/
  /* DECODE STAGE */
  /****************/

  stage_decode_t decode_state;
  always_ff @(posedge clk) begin
    if (rst) begin 
      decode_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_RESET };
    end else if (branch_taken) begin 
      // FIX: Bubbles MUST be tagged as CYCLE_TAKEN_BRANCH so the trace skips them
      decode_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_TAKEN_BRANCH };
    end else begin
        decode_state <= '{
          pc: f_pc_current,
          insn: f_insn,
          cycle_status: f_cycle_status
        };
    end
  end
  
  wire [255:0] d_disasm;
  Disasm #(
      .PREFIX("D")
  ) disasm_1decode (
      .insn  (decode_state.insn),
      .disasm(d_disasm)
  );

  wire [4:0] d_rs1 = decode_state.insn[19:15];
  wire [4:0] d_rs2 = decode_state.insn[24:20];

  logic wb_we;
  logic [4:0] wb_rd;
  logic [`REG_SIZE] wb_rd_data;
  wire [`REG_SIZE] d_rs1_data;
  wire [`REG_SIZE] d_rs2_data;

  RegFile rf (
      .clk(clk),
      .rst(rst),
      .rs1(d_rs1),
      .rs1_data(d_rs1_data),
      .rs2(d_rs2),
      .rs2_data(d_rs2_data),
      .rd(wb_rd),         
      .rd_data(wb_rd_data), 
      .we(wb_we)          
  );

  stage_execute_t execute_state;
  
  always_ff @(posedge clk) begin
      if (rst) begin 
          execute_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_RESET, rs1_data: 0, rs2_data: 0 };
      end else if (branch_taken) begin 
          // FIX: Bubbles MUST be tagged as CYCLE_TAKEN_BRANCH so the trace skips them
          execute_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_TAKEN_BRANCH, rs1_data: 0, rs2_data: 0 };
      end else begin
          execute_state <= '{
              pc: decode_state.pc,
              insn: decode_state.insn,
              cycle_status: decode_state.cycle_status,
              rs1_data: d_rs1_data,
              rs2_data: d_rs2_data
          };
      end
  end

  wire [255:0] x_disasm;
  Disasm #(
      .PREFIX("X")
  ) disasm_2execute (
      .insn  (execute_state.insn),
      .disasm(x_disasm)
  );

  // ==========================================
  // EXECUTE STAGE
  // ==========================================

  wire [6:0] x_opcode = execute_state.insn[6:0];
  wire [2:0] x_funct3 = execute_state.insn[14:12];
  wire [6:0] x_funct7 = execute_state.insn[31:25];

  wire [31:0] imm_i = {{20{execute_state.insn[31]}}, execute_state.insn[31:20]};
  wire [31:0] imm_s = {{20{execute_state.insn[31]}}, execute_state.insn[31:25], execute_state.insn[11:7]};
  wire [31:0] imm_b = {{20{execute_state.insn[31]}}, execute_state.insn[7], execute_state.insn[30:25], execute_state.insn[11:8], 1'b0};
  wire [31:0] imm_u = {execute_state.insn[31:12], 12'b0};
  wire [31:0] imm_j = {{12{execute_state.insn[31]}}, execute_state.insn[19:12], execute_state.insn[20], execute_state.insn[30:21], 1'b0};

  logic [`REG_SIZE] bypassed_rs1_data;
  logic [`REG_SIZE] bypassed_rs2_data;

  wire [4:0] x_rs1 = execute_state.insn[19:15];
  wire [4:0] x_rs2 = execute_state.insn[24:20];

  always_comb begin
      bypassed_rs1_data = execute_state.rs1_data;
      bypassed_rs2_data = execute_state.rs2_data;

      // MX Bypass (from Memory stage)
      if (memory_state.insn[11:7] != 5'd0 && memory_state.insn[11:7] == x_rs1 && 
         (memory_state.insn[6:0] != OpcodeStore) && (memory_state.insn[6:0] != OpcodeBranch)) begin
          bypassed_rs1_data = memory_state.alu_result;
      // WX Bypass (from Writeback stage)
      end else if (writeback_state.insn[11:7] != 5'd0 && writeback_state.insn[11:7] == x_rs1 && 
                  (writeback_state.insn[6:0] != OpcodeStore) && (writeback_state.insn[6:0] != OpcodeBranch)) begin
          bypassed_rs1_data = wb_rd_data; 
      end

      // MX Bypass for RS2
      if (memory_state.insn[11:7] != 5'd0 && memory_state.insn[11:7] == x_rs2 && 
         (memory_state.insn[6:0] != OpcodeStore) && (memory_state.insn[6:0] != OpcodeBranch)) begin
          bypassed_rs2_data = memory_state.alu_result;
      // WX Bypass for RS2
      end else if (writeback_state.insn[11:7] != 5'd0 && writeback_state.insn[11:7] == x_rs2 && 
                  (writeback_state.insn[6:0] != OpcodeStore) && (writeback_state.insn[6:0] != OpcodeBranch)) begin
          bypassed_rs2_data = wb_rd_data;
      end
  end

  logic [`REG_SIZE] alu_in1;
  logic [`REG_SIZE] alu_in2;

  always_comb begin
      alu_in1 = bypassed_rs1_data;
      alu_in2 = bypassed_rs2_data;

      case (x_opcode)
          OpcodeLui: begin
              alu_in1 = 32'd0;
              alu_in2 = imm_u;
          end
          OpcodeAuipc: begin
              alu_in1 = execute_state.pc;
              alu_in2 = imm_u;
          end
          OpcodeRegImm, OpcodeLoad, OpcodeJalr: begin
              alu_in2 = imm_i;
          end
          OpcodeStore: begin
              alu_in2 = imm_s;
          end
          OpcodeBranch: begin
              alu_in2 = bypassed_rs2_data;
          end
          OpcodeJal: begin
              alu_in1 = execute_state.pc;
              alu_in2 = 32'd4; 
          end
          default: begin
          end
      endcase
  end

  always_comb begin
      branch_taken = 1'b0;
      branch_target = execute_state.pc + imm_b; 

      if (x_opcode == OpcodeBranch) begin
          case (x_funct3)
              3'b000: branch_taken = (bypassed_rs1_data == bypassed_rs2_data); // BEQ
              3'b001: branch_taken = (bypassed_rs1_data != bypassed_rs2_data); // BNE
              3'b100: branch_taken = ($signed(bypassed_rs1_data) < $signed(bypassed_rs2_data)); // BLT
              3'b101: branch_taken = ($signed(bypassed_rs1_data) >= $signed(bypassed_rs2_data)); // BGE
              3'b110: branch_taken = (bypassed_rs1_data < bypassed_rs2_data); // BLTU
              3'b111: branch_taken = (bypassed_rs1_data >= bypassed_rs2_data); // BGEU
              default: branch_taken = 1'b0;
          endcase
      end else if (x_opcode == OpcodeJal) begin
          branch_taken = 1'b1;
          branch_target = execute_state.pc + imm_j;
      end else if (x_opcode == OpcodeJalr) begin
          branch_taken = 1'b1;
          branch_target = (bypassed_rs1_data + imm_i) & ~32'd1; 
      end
  end

  logic [`REG_SIZE] cla_b;
  logic cla_cin;
  wire [`REG_SIZE] cla_sum;
  
  wire is_sub = ((x_opcode == OpcodeRegReg) && (x_funct3 == 3'b000) && (x_funct7[5] == 1'b1)) || (x_opcode == OpcodeBranch);
  
  assign cla_b = is_sub ? ~alu_in2 : alu_in2;
  assign cla_cin = is_sub;

  CarryLookaheadAdder cla (
      .a(alu_in1),
      .b(cla_b),
      .cin(cla_cin),
      .sum(cla_sum)
  );

  logic [`REG_SIZE] alu_result;

  always_comb begin
      alu_result = 32'd0; 

      case (x_opcode)
          OpcodeLoad, OpcodeStore, OpcodeAuipc, OpcodeLui: begin
              alu_result = cla_sum; 
          end
          OpcodeJal, OpcodeJalr: begin
               alu_result = execute_state.pc + 4; 
          end
          OpcodeRegImm, OpcodeRegReg: begin
              case (x_funct3)
                  3'b000: alu_result = cla_sum; 
                  3'b001: alu_result = alu_in1 << alu_in2[4:0]; 
                  3'b010: alu_result = ($signed(alu_in1) < $signed(alu_in2)) ? 32'd1 : 32'd0; 
                  3'b011: alu_result = (alu_in1 < alu_in2) ? 32'd1 : 32'd0; 
                  3'b100: alu_result = alu_in1 ^ alu_in2; 
                  3'b101: begin
                      if (x_funct7[5] == 1'b1) 
                          alu_result = $signed(alu_in1) >>> alu_in2[4:0]; 
                      else 
                          alu_result = alu_in1 >> alu_in2[4:0]; 
                  end
                  3'b110: alu_result = alu_in1 | alu_in2; 
                  3'b111: alu_result = alu_in1 & alu_in2; 
                  default: alu_result = 32'd0;
              endcase
          end
          OpcodeBranch: begin
              alu_result = cla_sum; 
          end
          default: alu_result = 32'd0;
      endcase
  end

  stage_memory_t memory_state;
  
  always_ff @(posedge clk) begin
      if (rst) begin
          memory_state <= '{
              pc: 0,
              insn: 0,
              cycle_status: CYCLE_RESET,
              alu_result: 0,
              rs2_data: 0
          };
      end else begin
          memory_state <= '{
              pc: execute_state.pc,
              insn: execute_state.insn,
              // FIX: If a branch is taken, tag the branch instruction itself as CYCLE_TAKEN_BRANCH
              // so the trace skips it!
              cycle_status: branch_taken ? CYCLE_TAKEN_BRANCH : execute_state.cycle_status,
              alu_result: alu_result,
              rs2_data: bypassed_rs2_data 
          };
      end
  end

  wire [255:0] m_disasm;
  Disasm #(
      .PREFIX("M")
  ) disasm_3memory (
      .insn  (memory_state.insn),
      .disasm(m_disasm)
  );

  wire [6:0] m_opcode = memory_state.insn[6:0];
  wire [2:0] m_funct3 = memory_state.insn[14:12];

  assign store_data_to_dmem = memory_state.rs2_data;
  
  always_comb begin
      store_we_to_dmem = 4'b0000;
      addr_to_dmem = 32'd0; 

      if (m_opcode == OpcodeLoad || m_opcode == OpcodeStore) begin
          addr_to_dmem = memory_state.alu_result;
      end
      
      if (m_opcode == OpcodeStore) begin
          case (m_funct3)
              3'b000: store_we_to_dmem = 4'b0001; 
              3'b001: store_we_to_dmem = 4'b0011; 
              3'b010: store_we_to_dmem = 4'b1111; 
              default: store_we_to_dmem = 4'b0000;
          endcase
      end
  end

  stage_writeback_t writeback_state;
  
  always_ff @(posedge clk) begin
      if (rst) begin
          writeback_state <= '{
              pc: 0,
              insn: 0,
              cycle_status: CYCLE_RESET,
              alu_result: 0
          };
      end else begin
          writeback_state <= '{
              pc: memory_state.pc,
              insn: memory_state.insn,
              cycle_status: memory_state.cycle_status,
              alu_result: memory_state.alu_result
          };
      end
  end

  wire [255:0] w_disasm;
  Disasm #(
      .PREFIX("W")
  ) disasm_4writeback (
      .insn  (writeback_state.insn),
      .disasm(w_disasm)
  );

  wire [6:0] w_opcode = writeback_state.insn[6:0];
  wire [2:0] w_funct3 = writeback_state.insn[14:12];

  assign wb_rd = writeback_state.insn[11:7];

  always_comb begin
      wb_we = 1'b0;
      if (w_opcode == OpcodeLoad || w_opcode == OpcodeRegImm || w_opcode == OpcodeRegReg || 
          w_opcode == OpcodeLui || w_opcode == OpcodeAuipc || w_opcode == OpcodeJal || w_opcode == OpcodeJalr) begin
          wb_we = 1'b1;
      end
  end

  always_comb begin
      wb_rd_data = writeback_state.alu_result; 

      if (w_opcode == OpcodeLoad) begin
          case (w_funct3)
              3'b000: wb_rd_data = {{24{load_data_from_dmem[7]}}, load_data_from_dmem[7:0]};   
              3'b001: wb_rd_data = {{16{load_data_from_dmem[15]}}, load_data_from_dmem[15:0]}; 
              3'b010: wb_rd_data = load_data_from_dmem;                                        
              3'b100: wb_rd_data = {24'd0, load_data_from_dmem[7:0]};                          
              3'b101: wb_rd_data = {16'd0, load_data_from_dmem[15:0]};                         
              default: wb_rd_data = 32'd0;
          endcase
      end
  end

  // Clean, untampered trace outputs
  assign trace_completed_pc = writeback_state.pc;
  assign trace_completed_insn = writeback_state.insn;
  assign trace_completed_cycle_status = writeback_state.cycle_status;
  assign halt = (writeback_state.insn == 32'h00000073);

endmodule 

module MemorySingleCycle #(
    parameter int NUM_WORDS = 512
) (
    // rst for both imem and dmem
    input wire rst,

    // clock for both imem and dmem. The memory reads/writes on @(negedge clk)
    input wire clk,

    // must always be aligned to a 4B boundary
    input wire [`REG_SIZE] pc_to_imem,

    // the value at memory location pc_to_imem
    output logic [`REG_SIZE] insn_from_imem,

    // must always be aligned to a 4B boundary
    input wire [`REG_SIZE] addr_to_dmem,

    // the value at memory location addr_to_dmem
    output logic [`REG_SIZE] load_data_from_dmem,

    // the value to be written to addr_to_dmem, controlled by store_we_to_dmem
    input wire [`REG_SIZE] store_data_to_dmem,

    // Each bit determines whether to write the corresponding byte of store_data_to_dmem to memory location addr_to_dmem.
    // E.g., 4'b1111 will write 4 bytes. 4'b0001 will write only the least-significant byte.
    input wire [3:0] store_we_to_dmem
);

  // memory is arranged as an array of 4B words
  logic [`REG_SIZE] mem_array[NUM_WORDS];

`ifdef SYNTHESIS
  initial begin
    $readmemh("mem_initial_contents.hex", mem_array);
  end
`endif

  always_comb begin
    // memory addresses should always be 4B-aligned
    assert (pc_to_imem[1:0] == 2'b00);
    assert (addr_to_dmem[1:0] == 2'b00);
  end

  localparam int AddrMsb = $clog2(NUM_WORDS) + 1;
  localparam int AddrLsb = 2;

  always @(negedge clk) begin
    if (rst) begin
    end else begin
      insn_from_imem <= mem_array[{pc_to_imem[AddrMsb:AddrLsb]}];
    end
  end

  always @(negedge clk) begin
    if (rst) begin
    end else begin
      if (store_we_to_dmem[0]) begin
        mem_array[addr_to_dmem[AddrMsb:AddrLsb]][7:0] <= store_data_to_dmem[7:0];
      end
      if (store_we_to_dmem[1]) begin
        mem_array[addr_to_dmem[AddrMsb:AddrLsb]][15:8] <= store_data_to_dmem[15:8];
      end
      if (store_we_to_dmem[2]) begin
        mem_array[addr_to_dmem[AddrMsb:AddrLsb]][23:16] <= store_data_to_dmem[23:16];
      end
      if (store_we_to_dmem[3]) begin
        mem_array[addr_to_dmem[AddrMsb:AddrLsb]][31:24] <= store_data_to_dmem[31:24];
      end
      // dmem is "read-first": read returns value before the write
      load_data_from_dmem <= mem_array[{addr_to_dmem[AddrMsb:AddrLsb]}];
    end
  end
endmodule

/* This design has just one clock for both processor and memory. */
module Processor (
    input  wire  clk,
    input  wire  rst,
    output logic halt,
    output wire [`REG_SIZE] trace_completed_pc,
    output wire [`INSN_SIZE] trace_completed_insn,
    output cycle_status_e trace_completed_cycle_status
);

  wire [`INSN_SIZE] insn_from_imem;
  wire [`REG_SIZE] pc_to_imem, mem_data_addr, mem_data_loaded_value, mem_data_to_write;
  wire [3:0] mem_data_we;

  // This wire is set by cocotb to the name of the currently-running test, to make it easier
  // to see what is going on in the waveforms.
  wire [(8*32)-1:0] test_case;

  MemorySingleCycle #(
      .NUM_WORDS(8192)
  ) memory (
      .rst                (rst),
      .clk                (clk),
      // imem is read-only
      .pc_to_imem         (pc_to_imem),
      .insn_from_imem     (insn_from_imem),
      // dmem is read-write
      .addr_to_dmem       (mem_data_addr),
      .load_data_from_dmem(mem_data_loaded_value),
      .store_data_to_dmem (mem_data_to_write),
      .store_we_to_dmem   (mem_data_we)
  );

  DatapathPipelined datapath (
      .clk(clk),
      .rst(rst),
      .pc_to_imem(pc_to_imem),
      .insn_from_imem(insn_from_imem),
      .addr_to_dmem(mem_data_addr),
      .store_data_to_dmem(mem_data_to_write),
      .store_we_to_dmem(mem_data_we),
      .load_data_from_dmem(mem_data_loaded_value),
      .halt(halt),
      .trace_completed_pc(trace_completed_pc),
      .trace_completed_insn(trace_completed_insn),
      .trace_completed_cycle_status(trace_completed_cycle_status)
  );

endmodule
