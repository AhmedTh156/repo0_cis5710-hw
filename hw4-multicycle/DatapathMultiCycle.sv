/* Ahmed Tharwat Mohamed 52543358 */

`timescale 1ns / 1ns

// registers are 32 bits in RV32
`define REG_SIZE 31:0

// insns are 32 bits in RV32IM
`define INSN_SIZE 31:0

// RV opcodes are 7 bits
`define OPCODE_SIZE 6:0

`include "../hw2b-cla/CarryLookaheadAdder.sv"
`include "DividerUnsignedPipelined.sv"
`include "../hw3-singlecycle/cycle_status.sv"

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

  assign rs1_data = (rs1 == 5'd0) ? 32'd0 : regs[rs1];
  assign rs2_data = (rs2 == 5'd0) ? 32'd0 : regs[rs2];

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


module DatapathMultiCycle (
    input wire                clk,
    input wire                rst,
    output logic              halt,
    output logic [`REG_SIZE]  pc_to_imem,
    input wire [`INSN_SIZE]   insn_from_imem,
    output logic [`REG_SIZE]  addr_to_dmem,
    input logic [`REG_SIZE]   load_data_from_dmem,
    output logic [`REG_SIZE]  store_data_to_dmem,
    output logic [3:0]        store_we_to_dmem,
    output logic [`REG_SIZE]  trace_completed_pc,
    output logic [`INSN_SIZE] trace_completed_insn,
    output cycle_status_e     trace_completed_cycle_status
);

  assign trace_completed_pc = pcCurrent;
  
  // Directly output the instruction from memory for the trace
  assign trace_completed_insn = insn_from_imem;
  
  wire [6:0] insn_funct7;
  wire [4:0] insn_rs2;
  wire [4:0] insn_rs1;
  wire [2:0] insn_funct3;
  wire [4:0] insn_rd;
  wire [`OPCODE_SIZE] insn_opcode;

  assign {insn_funct7, insn_rs2, insn_rs1, insn_funct3, insn_rd, insn_opcode} = insn_from_imem;

  wire [11:0] imm_i = insn_from_imem[31:20];
  wire [ 4:0] imm_shamt = insn_from_imem[24:20];

  wire [11:0] imm_s;
  assign imm_s[11:5] = insn_funct7, imm_s[4:0] = insn_rd;

  wire [12:0] imm_b;
  assign {imm_b[12], imm_b[10:5]} = insn_funct7, {imm_b[4:1], imm_b[11]} = insn_rd, imm_b[0] = 1'b0;

  wire [20:0] imm_j;
  assign {imm_j[20], imm_j[10:1], imm_j[11], imm_j[19:12], imm_j[0]} = {insn_from_imem[31:12], 1'b0};

  wire [`REG_SIZE] imm_i_sext = {{20{imm_i[11]}}, imm_i[11:0]};
  wire [`REG_SIZE] imm_s_sext = {{20{imm_s[11]}}, imm_s[11:0]};
  wire [`REG_SIZE] imm_b_sext = {{19{imm_b[12]}}, imm_b[12:0]};
  wire [`REG_SIZE] imm_j_sext = {{11{imm_j[20]}}, imm_j[20:0]};
  wire [`REG_SIZE] imm_u = {insn_from_imem[31:12], 12'b0};

  localparam bit [`OPCODE_SIZE] OpLoad = 7'b00_000_11;
  localparam bit [`OPCODE_SIZE] OpStore = 7'b01_000_11;
  localparam bit [`OPCODE_SIZE] OpBranch = 7'b11_000_11;
  localparam bit [`OPCODE_SIZE] OpJalr = 7'b11_001_11;
  localparam bit [`OPCODE_SIZE] OpJal = 7'b11_011_11;
  localparam bit [`OPCODE_SIZE] OpRegImm = 7'b00_100_11;
  localparam bit [`OPCODE_SIZE] OpRegReg = 7'b01_100_11;
  localparam bit [`OPCODE_SIZE] OpEnviron = 7'b11_100_11;
  localparam bit [`OPCODE_SIZE] OpAuipc = 7'b00_101_11;
  localparam bit [`OPCODE_SIZE] OpLui = 7'b01_101_11;

  wire insn_ecall = insn_opcode == OpEnviron && insn_from_imem[31:7] == 25'd0;
  wire insn_sub   = insn_opcode == OpRegReg && insn_from_imem[14:12] == 3'b000 && insn_from_imem[31:25] == 7'b0100000;
  wire insn_srai  = insn_opcode == OpRegImm && insn_from_imem[14:12] == 3'b101 && insn_from_imem[31:25] == 7'b0100000;
  wire insn_sra   = insn_opcode == OpRegReg && insn_from_imem[14:12] == 3'b101 && insn_from_imem[31:25] == 7'b0100000;
  
  // --- DIVIDER MULTICYCLE STALL LOGIC ---
  wire is_divide_insn = (insn_opcode == OpRegReg) && 
                        (insn_funct7 == 7'd1) && 
                        (insn_funct3 == 3'b100 || insn_funct3 == 3'b101 || 
                         insn_funct3 == 3'b110 || insn_funct3 == 3'b111);

  logic [3:0] div_wait_cycles;
  always_ff @(posedge clk) begin
      if (rst) begin
          div_wait_cycles <= 4'd0;
      end else if (is_divide_insn && div_wait_cycles < 4'd8) begin
          div_wait_cycles <= div_wait_cycles + 1'b1;
      end else begin
          div_wait_cycles <= 4'd0;
      end
  end

  wire stall_processor = (is_divide_insn && div_wait_cycles < 4'd8);

  // Update trace status. (If CYCLE_DIVIDER_STALL errors out, revert this to CYCLE_NO_STALL)
  assign trace_completed_cycle_status = CYCLE_NO_STALL;
  // ---------------------------------------

  logic [`REG_SIZE] pcNext, pcCurrent;
  always @(posedge clk) begin
    if (rst) begin
      pcCurrent <= 32'd0;
    end else if (!stall_processor) begin // ONLY update PC if we are not stalling!
      pcCurrent <= pcNext;
    end
  end
  assign pc_to_imem = pcCurrent;

  logic [`REG_SIZE] cycles_current, num_insns_current;
  always @(posedge clk) begin
    if (rst) begin
      cycles_current <= 0;
      num_insns_current <= 0;
    end else begin
      cycles_current <= cycles_current + 1;
      if (!rst && !stall_processor) begin
        num_insns_current <= num_insns_current + 1;
      end
    end
  end

  wire [`REG_SIZE] rs1_data, rs2_data;
  logic reg_we;            
  logic [`REG_SIZE] rd_data;
  RegFile rf (
    .clk(clk),
    .rst(rst),
    .we(reg_we),           
    .rd(insn_rd),          
    .rd_data(rd_data),     
    .rs1(insn_rs1),        
    .rs2(insn_rs2),        
    .rs1_data(rs1_data),
    .rs2_data(rs2_data)
  );

  logic [`REG_SIZE] cla_a, cla_b;
  logic cla_cin;
  wire [`REG_SIZE] cla_sum;
  CarryLookaheadAdder cla (
    .a(cla_a),
    .b(cla_b),
    .cin(cla_cin),
    .sum(cla_sum)
  );
  
  logic signed [64:0] product_signed, product_su;
  logic [63:0] product_unsigned;
  assign product_signed = $signed(rs1_data) * $signed(rs2_data);
  assign product_su = $signed(rs1_data) * $signed({1'b0, rs2_data});
  assign product_unsigned = rs1_data * rs2_data;

  logic rs1_is_neg, rs2_is_neg;
  logic [31:0] rs1_abs, rs2_abs;
  assign rs1_is_neg = rs1_data[31];
  assign rs2_is_neg = rs2_data[31];
  assign rs1_abs = rs1_is_neg ? (~rs1_data + 1'b1) : rs1_data;
  assign rs2_abs = rs2_is_neg ? (~rs2_data + 1'b1) : rs2_data;

  logic [31:0] div_dividend, div_divisor, div_quotient, div_remainder;

  // --- CHANGED TO PIPELINED DIVIDER ---
  DividerUnsignedPipelined divider (
      .clk(clk),
      .rst(rst),
      .stall(1'b0), // The divider itself doesn't need to stall internally for HW4
      .i_dividend(div_dividend),
      .i_divisor(div_divisor),
      .o_remainder(div_remainder),
      .o_quotient(div_quotient)
  );

  logic [31:0] div_quotient_signed, div_remainder_signed;
  logic q_is_neg, r_is_neg;
  assign q_is_neg = rs1_is_neg ^ rs2_is_neg;
  assign r_is_neg = rs1_is_neg;
  assign div_quotient_signed = q_is_neg ? (~div_quotient + 1'b1) : div_quotient;
  assign div_remainder_signed = r_is_neg ? (~div_remainder + 1'b1) : div_remainder;

  always_comb begin
      if (insn_funct3 == 3'b101 || insn_funct3 == 3'b111) begin
          div_dividend = rs1_data;
          div_divisor = rs2_data;
      end else begin
          div_dividend = rs1_abs;
          div_divisor = rs2_abs;
      end
  end

  logic take_branch;
  logic is_jump;
  logic [`REG_SIZE] jump_target;

  logic [31:0] mem_addr;
  logic [1:0] mem_offset;
  logic [31:0] shifted_load_data;

  always_comb begin
    reg_we = 1'b0;
    rd_data = 32'd0;
    halt = 1'b0;

    take_branch = 1'b0;
    is_jump = 1'b0;
    jump_target = 32'd0;

    cla_a = 32'd0;
    cla_b = 32'd0;
    cla_cin = 1'b0;

    addr_to_dmem = 32'd0;
    store_we_to_dmem = 4'b0000;
    store_data_to_dmem = 32'd0;
    
    mem_addr = 32'd0;
    mem_offset = 2'd0;
    shifted_load_data = 32'd0;

    case (insn_opcode)
      OpLui: begin
        reg_we = 1'b1;
        rd_data = imm_u;
      end

      OpAuipc: begin
        reg_we = 1'b1;
        rd_data = pcCurrent + imm_u;
      end

      OpJal: begin
        reg_we = 1'b1;
        rd_data = pcCurrent + 32'd4;
        is_jump = 1'b1;
        jump_target = pcCurrent + imm_j_sext;
      end

      OpJalr: begin
        reg_we = 1'b1;
        rd_data = pcCurrent + 32'd4;
        is_jump = 1'b1;
        jump_target = (rs1_data + imm_i_sext) & 32'hFFFFFFFE;
      end

      OpLoad: begin
        reg_we = 1'b1;
        mem_addr = rs1_data + imm_i_sext;
        addr_to_dmem = {mem_addr[31:2], 2'b00};
        mem_offset = mem_addr[1:0];
        shifted_load_data = load_data_from_dmem >> ({3'b000, mem_offset} * 8);

        case (insn_funct3)
            3'b000: rd_data = {{24{shifted_load_data[7]}}, shifted_load_data[7:0]};
            3'b001: rd_data = {{16{shifted_load_data[15]}}, shifted_load_data[15:0]};
            3'b010: rd_data = shifted_load_data;
            3'b100: rd_data = {24'd0, shifted_load_data[7:0]};
            3'b101: rd_data = {16'd0, shifted_load_data[15:0]};
            default: ;
        endcase
      end

      OpStore: begin
        mem_addr = rs1_data + imm_s_sext;
        addr_to_dmem = {mem_addr[31:2], 2'b00};
        mem_offset = mem_addr[1:0];

        case (insn_funct3)
            3'b000: begin
                store_we_to_dmem = 4'b0001 << mem_offset;
                store_data_to_dmem = rs2_data << ({3'b000, mem_offset} * 8);
            end
            3'b001: begin
                store_we_to_dmem = 4'b0011 << mem_offset;
                store_data_to_dmem = rs2_data << ({3'b000, mem_offset} * 8);
            end
            3'b010: begin
                store_we_to_dmem = 4'b1111;
                store_data_to_dmem = rs2_data;
            end
            default: ;
        endcase
      end

      OpRegImm: begin
        reg_we = 1'b1;
        case (insn_funct3)
          3'b000: begin
            cla_a = rs1_data;
            cla_b = imm_i_sext;
            cla_cin = 1'b0;
            rd_data = cla_sum;
          end
          3'b001: rd_data = rs1_data << imm_shamt;
          3'b010: rd_data = ($signed(rs1_data) < $signed(imm_i_sext)) ? 32'd1 : 32'd0;
          3'b011: rd_data = (rs1_data < imm_i_sext) ? 32'd1 : 32'd0;
          3'b100: rd_data = rs1_data ^ imm_i_sext;
          3'b101: begin
            if (insn_srai) rd_data = $signed(rs1_data) >>> imm_shamt;
            else           rd_data = rs1_data >> imm_shamt;
          end
          3'b110: rd_data = rs1_data | imm_i_sext;
          3'b111: rd_data = rs1_data & imm_i_sext;
          default: ;
        endcase
      end

      OpBranch: begin
        case (insn_funct3)
          3'b000: take_branch = (rs1_data == rs2_data);
          3'b001: take_branch = (rs1_data != rs2_data);
          3'b100: take_branch = ($signed(rs1_data) < $signed(rs2_data));
          3'b101: take_branch = ($signed(rs1_data) >= $signed(rs2_data));
          3'b110: take_branch = (rs1_data < rs2_data);
          3'b111: take_branch = (rs1_data >= rs2_data);
          default: ;
        endcase
      end

      OpRegReg: begin
        reg_we = 1'b1;
        if (insn_funct7 == 7'd1) begin
            case (insn_funct3)
                3'b000: rd_data = product_unsigned[31:0];
                3'b001: rd_data = product_signed[63:32];
                3'b010: rd_data = product_su[63:32];
                3'b011: rd_data = product_unsigned[63:32];
                3'b100: begin
                    if (rs2_data == 32'd0) rd_data = 32'hFFFFFFFF;
                    else if (rs1_data == 32'h80000000 && rs2_data == 32'hFFFFFFFF) rd_data = 32'h80000000;
                    else rd_data = div_quotient_signed;
                end
                3'b101: begin
                    if (rs2_data == 32'd0) rd_data = 32'hFFFFFFFF;
                    else rd_data = div_quotient;
                end
                3'b110: begin
                    if (rs2_data == 32'd0) rd_data = rs1_data;
                    else if (rs1_data == 32'h80000000 && rs2_data == 32'hFFFFFFFF) rd_data = 32'd0;
                    else rd_data = div_remainder_signed;
                end
                3'b111: begin
                    if (rs2_data == 32'd0) rd_data = rs1_data;
                    else rd_data = div_remainder;
                end
                default: ;
            endcase
        end else begin
            case (insn_funct3)
              3'b000: begin
                cla_a = rs1_data;
                cla_b = insn_sub ? ~rs2_data : rs2_data;
                cla_cin = insn_sub ? 1'b1 : 1'b0;
                rd_data = cla_sum;
              end
              3'b001: rd_data = rs1_data << rs2_data[4:0];
              3'b010: rd_data = ($signed(rs1_data) < $signed(rs2_data)) ? 32'd1 : 32'd0;
              3'b011: rd_data = (rs1_data < rs2_data) ? 32'd1 : 32'd0;
              3'b100: rd_data = rs1_data ^ rs2_data;
              3'b101: begin
                if (insn_sra) rd_data = $signed(rs1_data) >>> rs2_data[4:0];
                else          rd_data = rs1_data >> rs2_data[4:0];
              end
              3'b110: rd_data = rs1_data | rs2_data;
              3'b111: rd_data = rs1_data & rs2_data;
              default: ;
            endcase
        end
      end

      OpEnviron: begin
        if (insn_ecall) halt = 1'b1;
      end
      
      default: ;
    endcase

    if (is_jump) begin
        pcNext = jump_target;
    end else if (take_branch) begin
        pcNext = pcCurrent + imm_b_sext;
    end else begin
        pcNext = pcCurrent + 32'd4;
    end

    // --- STALL OVERRIDE ---
    // If the processor is waiting on the divider, force writes/halt off
    if (stall_processor) begin
        reg_we = 1'b0;
        store_we_to_dmem = 4'b0000;
        halt = 1'b0;
    end
  end

endmodule


module MemorySingleCycle #(
    parameter int NUM_WORDS = 512
) (
    input wire rst,
    input wire clock_mem,
    input wire [`REG_SIZE] pc_to_imem,
    output logic [`INSN_SIZE] insn_from_imem,
    input wire [`REG_SIZE] addr_to_dmem,
    output logic [`REG_SIZE] load_data_from_dmem,
    input wire [`REG_SIZE] store_data_to_dmem,
    input wire [3:0] store_we_to_dmem
);

  logic [`REG_SIZE] mem_array[NUM_WORDS];

`ifdef SYNTHESIS
  initial begin
    $readmemh("mem_initial_contents.hex", mem_array);
  end
`endif

  always_comb begin
    assert (pc_to_imem[1:0] == 2'b00);
    assert (addr_to_dmem[1:0] == 2'b00);
  end

  localparam int AddrMsb = $clog2(NUM_WORDS) + 1;
  localparam int AddrLsb = 2;

  always @(posedge clock_mem) begin
    if (rst) begin
        insn_from_imem <= 32'h00000013; // Force NOP output during reset
    end else begin
      insn_from_imem <= mem_array[{pc_to_imem[AddrMsb:AddrLsb]}];
    end
  end

  always @(negedge clock_mem) begin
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
      load_data_from_dmem <= mem_array[{addr_to_dmem[AddrMsb:AddrLsb]}];
    end
  end
endmodule


module Processor (
    input wire               clock_proc,
    input wire               clock_mem,
    input wire               rst,
    output wire [`REG_SIZE]  trace_completed_pc,
    output wire [`INSN_SIZE] trace_completed_insn,
    output cycle_status_e    trace_completed_cycle_status, 
    output logic             halt
);

  wire [`REG_SIZE] pc_to_imem, mem_data_addr, mem_data_loaded_value, mem_data_to_write;
  wire [`INSN_SIZE] insn_from_imem;
  wire [3:0] mem_data_we;

  wire [(8*32)-1:0] test_case;

  MemorySingleCycle #(
      .NUM_WORDS(8192)
  ) memory (
      .rst      (rst),
      .clock_mem (clock_mem),
      .pc_to_imem(pc_to_imem),
      .insn_from_imem(insn_from_imem),
      .addr_to_dmem(mem_data_addr),
      .load_data_from_dmem(mem_data_loaded_value),
      .store_data_to_dmem (mem_data_to_write),
      .store_we_to_dmem  (mem_data_we)
  );

  // FIXED: Instantiate the new DatapathMultiCycle
  DatapathMultiCycle datapath (
      .clk(clock_proc),
      .rst(rst),
      .pc_to_imem(pc_to_imem),
      .insn_from_imem(insn_from_imem),
      .addr_to_dmem(mem_data_addr),
      .store_data_to_dmem(mem_data_to_write),
      .store_we_to_dmem(mem_data_we),
      .load_data_from_dmem(mem_data_loaded_value),
      .trace_completed_pc(trace_completed_pc),
      .trace_completed_insn(trace_completed_insn),
      .trace_completed_cycle_status(trace_completed_cycle_status),
      .halt(halt)
  );

endmodule
