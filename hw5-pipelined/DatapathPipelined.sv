`timescale 1ns / 1ns

`define REG_SIZE 31:0
`define INSN_SIZE 31:0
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

module Disasm #(byte PREFIX = "D") (input wire [31:0] insn, output wire [(8*32)-1:0] disasm);
`ifndef SYNTHESIS
  string disasm_string; always_comb disasm_string = rv_disasm(insn);
  genvar i; for (i = 3; i < 32; i = i + 1) begin : gen_disasm assign disasm[((i+1-3)*8)-1-:8] = disasm_string[31-i]; end
  assign disasm[255-:8] = PREFIX; assign disasm[247-:8] = ":"; assign disasm[239-:8] = " ";
`endif
endmodule

module RegFile (
    input logic [4:0] rd, input logic [`REG_SIZE] rd_data,
    input logic [4:0] rs1, output logic [`REG_SIZE] rs1_data,
    input logic [4:0] rs2, output logic [`REG_SIZE] rs2_data,
    input logic clk, input logic we, input logic rst
);
  localparam int NumRegs = 32; logic [`REG_SIZE] regs[NumRegs];
  assign rs1_data = (rs1 == 5'd0) ? 32'd0 : (we && (rd == rs1)) ? rd_data : regs[rs1];
  assign rs2_data = (rs2 == 5'd0) ? 32'd0 : (we && (rd == rs2)) ? rd_data : regs[rs2];
  always_ff @(posedge clk) begin
      if (rst) for (int i = 0; i < NumRegs; i++) regs[i] <= 32'd0;
      else if (we && (rd != 5'd0)) regs[rd] <= rd_data;
  end
endmodule

typedef struct packed { logic [`REG_SIZE] pc; logic [`INSN_SIZE] insn; cycle_status_e cycle_status; } stage_decode_t;
typedef struct packed { logic [`REG_SIZE] pc; logic [`INSN_SIZE] insn; cycle_status_e cycle_status; logic [`REG_SIZE] rs1_data; logic [`REG_SIZE] rs2_data; } stage_execute_t;
typedef struct packed { logic [`REG_SIZE] pc; logic [`INSN_SIZE] insn; cycle_status_e cycle_status; logic [`REG_SIZE] alu_result; logic [`REG_SIZE] rs2_data; } stage_memory_t;
typedef struct packed { logic [`REG_SIZE] pc; logic [`INSN_SIZE] insn; cycle_status_e cycle_status; logic [`REG_SIZE] alu_result; logic [`REG_SIZE] load_data; } stage_writeback_t;

typedef struct packed {
    logic valid;
    logic [`REG_SIZE] pc;
    logic [`INSN_SIZE] insn;
    cycle_status_e cycle_status;
    logic [4:0] rd;
    logic sign_a;
    logic sign_b;
    logic is_rem;
} div_pipe_t;

module DatapathPipelined (
    input wire clk, input wire rst,
    output logic [`REG_SIZE] pc_to_imem, input wire [`INSN_SIZE] insn_from_imem,
    output logic [`REG_SIZE] addr_to_dmem, input wire [`REG_SIZE] load_data_from_dmem,
    output logic [`REG_SIZE] store_data_to_dmem, output logic [3:0] store_we_to_dmem,
    output logic halt,
    
    output logic [`REG_SIZE] trace_writeback_pc,
    output logic [`INSN_SIZE] trace_writeback_insn,
    output cycle_status_e trace_writeback_cycle_status,
    output logic [`REG_SIZE] trace_completed_pc,
    output logic [`INSN_SIZE] trace_completed_insn,
    output cycle_status_e trace_completed_cycle_status
);

  localparam bit [`OPCODE_SIZE] OpcodeLoad = 7'b00_000_11, OpcodeStore = 7'b01_000_11, OpcodeBranch = 7'b11_000_11, OpcodeJalr = 7'b11_001_11, OpcodeJal = 7'b11_011_11, OpcodeRegImm = 7'b00_100_11, OpcodeRegReg = 7'b01_100_11, OpcodeAuipc = 7'b00_101_11, OpcodeLui = 7'b01_101_11;

  logic [`REG_SIZE] cycles_current;
  always_ff @(posedge clk) begin if (rst) cycles_current <= 0; else cycles_current <= cycles_current + 1; end

  // -------------------------------------------------------------
  // STAGE REGISTERS & PIPELINES
  // -------------------------------------------------------------
  logic branch_taken; logic [`REG_SIZE] branch_target;
  stage_decode_t decode_state; stage_execute_t execute_state; stage_memory_t memory_state; stage_writeback_t writeback_state;

  div_pipe_t div_pipe[7];

  // -------------------------------------------------------------
  // HAZARD DETECTION
  // -------------------------------------------------------------
  wire [4:0] d_rs1 = decode_state.insn[19:15]; wire [4:0] d_rs2 = decode_state.insn[24:20]; wire [4:0] d_rd = decode_state.insn[11:7];
  wire [6:0] d_op = decode_state.insn[6:0];
  wire d_uses_rs1 = (d_op != OpcodeLui && d_op != OpcodeAuipc && d_op != OpcodeJal && decode_state.insn != 0);
  wire d_uses_rs2 = (d_op == OpcodeRegReg || d_op == OpcodeStore || d_op == OpcodeBranch);
  
  wire is_x_div = (execute_state.cycle_status == CYCLE_NO_STALL && execute_state.insn[6:0] == OpcodeRegReg && execute_state.insn[31:25] == 7'b0000001 && execute_state.insn[14] == 1'b1);
  wire is_d_div = (decode_state.cycle_status == CYCLE_NO_STALL && d_op == OpcodeRegReg && decode_state.insn[31:25] == 7'b0000001 && decode_state.insn[14] == 1'b1);

  wire any_div_in_flight = is_x_div | div_pipe[0].valid | div_pipe[1].valid | div_pipe[2].valid | div_pipe[3].valid | div_pipe[4].valid | div_pipe[5].valid | div_pipe[6].valid;

  logic load_use_hazard;
  always_comb begin
      load_use_hazard = 1'b0;
      if (execute_state.cycle_status == CYCLE_NO_STALL && execute_state.insn[6:0] == OpcodeLoad && execute_state.insn[11:7] != 0) begin
          if (d_uses_rs1 && d_rs1 == execute_state.insn[11:7]) load_use_hazard = 1'b1;
          if (d_uses_rs2 && d_rs2 == execute_state.insn[11:7]) load_use_hazard = 1'b1;
      end
  end

  logic div_hazard;
  always_comb begin
      div_hazard = 1'b0;
      if (decode_state.cycle_status == CYCLE_NO_STALL && any_div_in_flight) begin
          if (!is_d_div) begin
              div_hazard = 1'b1; 
          end else begin
              if (is_x_div && execute_state.insn[11:7] != 0) begin
                  if (d_uses_rs1 && d_rs1 == execute_state.insn[11:7]) div_hazard = 1'b1;
                  if (d_uses_rs2 && d_rs2 == execute_state.insn[11:7]) div_hazard = 1'b1;
                  if (d_rd != 0 && d_rd == execute_state.insn[11:7]) div_hazard = 1'b1;
              end
              for (int i=0; i<7; i++) begin
                  if (div_pipe[i].valid && div_pipe[i].rd != 0) begin
                      if (d_uses_rs1 && d_rs1 == div_pipe[i].rd) div_hazard = 1'b1;
                      if (d_uses_rs2 && d_rs2 == div_pipe[i].rd) div_hazard = 1'b1;
                      if (d_rd != 0 && d_rd == div_pipe[i].rd) div_hazard = 1'b1;
                  end
              end
          end
      end
  end

  wire stall_f_d = load_use_hazard || div_hazard;

  /***************/
  /* FETCH STAGE */
  /***************/
  logic [`REG_SIZE] f_pc_current;
  always_ff @(posedge clk) begin
    if (rst) f_pc_current <= 32'd0; 
    else if (branch_taken) f_pc_current <= branch_target; 
    else if (!stall_f_d) f_pc_current <= f_pc_current + 4;
  end
  assign pc_to_imem = f_pc_current & 32'hFFFFFFFC;
  wire [`REG_SIZE] f_insn = insn_from_imem;

  /****************/
  /* DECODE STAGE */
  /****************/
  always_ff @(posedge clk) begin
    if (rst) decode_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_RESET };
    else if (branch_taken) decode_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_TAKEN_BRANCH };
    else if (!stall_f_d) decode_state <= '{ pc: f_pc_current, insn: f_insn, cycle_status: CYCLE_NO_STALL };
  end

  logic wb_we; logic [4:0] wb_rd; logic [`REG_SIZE] wb_rd_data; wire [`REG_SIZE] d_rs1_data, d_rs2_data;
  RegFile rf (.clk(clk), .rst(rst), .rs1(d_rs1), .rs1_data(d_rs1_data), .rs2(d_rs2), .rs2_data(d_rs2_data), .rd(wb_rd), .rd_data(wb_rd_data), .we(wb_we));

  /*****************/
  /* EXECUTE STAGE */
  /*****************/
  always_ff @(posedge clk) begin
      if (rst) execute_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_RESET, rs1_data: 0, rs2_data: 0 };
      else if (branch_taken) execute_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_TAKEN_BRANCH, rs1_data: 0, rs2_data: 0 };
      else if (stall_f_d) execute_state <= '{ pc: 0, insn: 0, cycle_status: div_hazard ? CYCLE_DIV : CYCLE_NO_STALL, rs1_data: 0, rs2_data: 0 };
      else execute_state <= '{ pc: decode_state.pc, insn: decode_state.insn, cycle_status: decode_state.cycle_status, rs1_data: d_rs1_data, rs2_data: d_rs2_data };
  end

  wire [6:0] x_opcode = execute_state.insn[6:0]; wire [2:0] x_funct3 = execute_state.insn[14:12]; wire [6:0] x_funct7 = execute_state.insn[31:25];
  wire [31:0] imm_i = {{20{execute_state.insn[31]}}, execute_state.insn[31:20]};
  wire [31:0] imm_s = {{20{execute_state.insn[31]}}, execute_state.insn[31:25], execute_state.insn[11:7]};
  wire [31:0] imm_b = {{20{execute_state.insn[31]}}, execute_state.insn[7], execute_state.insn[30:25], execute_state.insn[11:8], 1'b0};
  wire [31:0] imm_u = {execute_state.insn[31:12], 12'b0};
  wire [31:0] imm_j = {{12{execute_state.insn[31]}}, execute_state.insn[19:12], execute_state.insn[20], execute_state.insn[30:21], 1'b0};

  logic [`REG_SIZE] bypassed_rs1_data, bypassed_rs2_data;
  wire [4:0] x_rs1 = execute_state.insn[19:15]; wire [4:0] x_rs2 = execute_state.insn[24:20];
  
  always_comb begin
      bypassed_rs1_data = execute_state.rs1_data; bypassed_rs2_data = execute_state.rs2_data;
      if (memory_state.cycle_status == CYCLE_NO_STALL && memory_state.insn[11:7] != 5'd0 && memory_state.insn[11:7] == x_rs1 && (memory_state.insn[6:0] != OpcodeStore) && (memory_state.insn[6:0] != OpcodeBranch) && (memory_state.insn[6:0] != OpcodeLoad)) bypassed_rs1_data = memory_state.alu_result;
      else if (writeback_state.cycle_status == CYCLE_NO_STALL && writeback_state.insn[11:7] != 5'd0 && writeback_state.insn[11:7] == x_rs1 && (writeback_state.insn[6:0] != OpcodeStore) && (writeback_state.insn[6:0] != OpcodeBranch)) bypassed_rs1_data = wb_rd_data; 
      
      if (memory_state.cycle_status == CYCLE_NO_STALL && memory_state.insn[11:7] != 5'd0 && memory_state.insn[11:7] == x_rs2 && (memory_state.insn[6:0] != OpcodeStore) && (memory_state.insn[6:0] != OpcodeBranch) && (memory_state.insn[6:0] != OpcodeLoad)) bypassed_rs2_data = memory_state.alu_result;
      else if (writeback_state.cycle_status == CYCLE_NO_STALL && writeback_state.insn[11:7] != 5'd0 && writeback_state.insn[11:7] == x_rs2 && (writeback_state.insn[6:0] != OpcodeStore) && (writeback_state.insn[6:0] != OpcodeBranch)) bypassed_rs2_data = wb_rd_data;
  end

  logic [`REG_SIZE] alu_in1, alu_in2;
  always_comb begin
      alu_in1 = bypassed_rs1_data; alu_in2 = bypassed_rs2_data;
      case (x_opcode)
          OpcodeLui: begin alu_in1 = 32'd0; alu_in2 = imm_u; end
          OpcodeAuipc: begin alu_in1 = execute_state.pc; alu_in2 = imm_u; end
          OpcodeRegImm, OpcodeLoad, OpcodeJalr: begin alu_in2 = imm_i; end
          OpcodeStore: begin alu_in2 = imm_s; end
          OpcodeBranch: begin alu_in2 = bypassed_rs2_data; end
          OpcodeJal: begin alu_in1 = execute_state.pc; alu_in2 = 32'd4; end
          default: ; 
      endcase
  end

  always_comb begin
      branch_taken = 1'b0; 
      branch_target = execute_state.pc + imm_b; 
      if (execute_state.cycle_status == CYCLE_NO_STALL) begin
          if (x_opcode == OpcodeBranch) begin
              case (x_funct3)
                  3'b000: branch_taken = (bypassed_rs1_data == bypassed_rs2_data);
                  3'b001: branch_taken = (bypassed_rs1_data != bypassed_rs2_data);
                  3'b100: branch_taken = ($signed(bypassed_rs1_data) < $signed(bypassed_rs2_data));
                  3'b101: branch_taken = ($signed(bypassed_rs1_data) >= $signed(bypassed_rs2_data));
                  3'b110: branch_taken = (bypassed_rs1_data < bypassed_rs2_data);
                  3'b111: branch_taken = (bypassed_rs1_data >= bypassed_rs2_data);
                  default: branch_taken = 1'b0; 
              endcase
          end else if (x_opcode == OpcodeJal) begin branch_taken = 1'b1; branch_target = execute_state.pc + imm_j;
          end else if (x_opcode == OpcodeJalr) begin branch_taken = 1'b1; branch_target = (bypassed_rs1_data + imm_i) & ~32'd1; end
      end
  end

  // ALU & Multiplier logic
  wire is_x_mul = (x_opcode == OpcodeRegReg) && (x_funct7 == 7'b0000001) && (x_funct3[2] == 1'b0);
  logic signed [32:0] mul_a, mul_b; logic [65:0] mul_result;
  always_comb begin
      mul_a = { (x_funct3 == 3'b000 || x_funct3 == 3'b001 || x_funct3 == 3'b010) ? alu_in1[31] : 1'b0, alu_in1 };
      mul_b = { (x_funct3 == 3'b000 || x_funct3 == 3'b001) ? alu_in2[31] : 1'b0, alu_in2 };
      mul_result = $signed(mul_a) * $signed(mul_b);
  end

  wire [`REG_SIZE] cla_sum;
  CarryLookaheadAdder cla (.a(alu_in1), .b((((x_opcode == OpcodeRegReg) && (x_funct3 == 3'b000) && (x_funct7[5])) || (x_opcode == OpcodeBranch)) ? ~alu_in2 : alu_in2), .cin(((x_opcode == OpcodeRegReg) && (x_funct3 == 3'b000) && (x_funct7[5])) || (x_opcode == OpcodeBranch)), .sum(cla_sum));

  logic [`REG_SIZE] alu_result;
  always_comb begin
      alu_result = 32'd0; 
      if (is_x_mul) begin
          case (x_funct3)
              3'b000: alu_result = mul_result[31:0]; 
              3'b001, 3'b010, 3'b011: alu_result = mul_result[63:32]; 
              default: alu_result = 32'd0;
          endcase
      end else begin
          case (x_opcode)
              OpcodeLoad, OpcodeStore, OpcodeAuipc, OpcodeLui: alu_result = cla_sum; 
              OpcodeJal, OpcodeJalr: alu_result = execute_state.pc + 4; 
              OpcodeRegImm, OpcodeRegReg: begin
                  if (x_opcode == OpcodeRegReg && x_funct7 == 7'b0000001) alu_result = 32'd0;
                  else begin
                      case (x_funct3)
                          3'b000: alu_result = cla_sum; 
                          3'b001: alu_result = alu_in1 << alu_in2[4:0]; 
                          3'b010: alu_result = ($signed(alu_in1) < $signed(alu_in2)) ? 32'd1 : 32'd0; 
                          3'b011: alu_result = (alu_in1 < alu_in2) ? 32'd1 : 32'd0; 
                          3'b100: alu_result = alu_in1 ^ alu_in2; 
                          3'b101: begin
                              if (x_funct7[5]) alu_result = $unsigned($signed(alu_in1) >>> alu_in2[4:0]);
                              else alu_result = alu_in1 >> alu_in2[4:0];
                          end
                          3'b110: alu_result = alu_in1 | alu_in2; 
                          3'b111: alu_result = alu_in1 & alu_in2; 
                          default: alu_result = 32'd0;
                      endcase
                  end
              end
              OpcodeBranch: alu_result = cla_sum; 
              default: alu_result = 32'd0; 
          endcase
      end
  end

  // Divider Integration
  wire div_sign_a = (x_funct3 == 3'b100 || x_funct3 == 3'b110) && alu_in1[31];
  wire div_sign_b = (x_funct3 == 3'b100 || x_funct3 == 3'b110) && alu_in2[31];
  wire [31:0] div_in_a = div_sign_a ? (~alu_in1 + 1) : alu_in1;
  wire [31:0] div_in_b = div_sign_b ? (~alu_in2 + 1) : alu_in2;
  wire [31:0] div_quotient, div_remainder;
  
  DividerUnsignedPipelined divider (.clk(clk), .rst(rst), .stall(1'b0), .i_dividend(div_in_a), .i_divisor(div_in_b), .o_quotient(div_quotient), .o_remainder(div_remainder));

  always_ff @(posedge clk) begin
      if (rst) begin
          for(int i=0; i<7; i++) div_pipe[i] <= 0;
      end else begin
          for(int i=1; i<7; i++) div_pipe[i] <= div_pipe[i-1];
          if (is_x_div && !branch_taken) div_pipe[0] <= '{valid: 1'b1, pc: execute_state.pc, insn: execute_state.insn, cycle_status: execute_state.cycle_status, rd: execute_state.insn[11:7], sign_a: div_sign_a, sign_b: div_sign_b, is_rem: x_funct3[1]};
          else div_pipe[0] <= 0;
      end
  end

  wire out_sign_q = div_pipe[6].sign_a ^ div_pipe[6].sign_b;
  wire out_sign_r = div_pipe[6].sign_a;
  wire [31:0] fixed_quotient = (out_sign_q && div_quotient != 0) ? (~div_quotient + 1) : div_quotient;
  wire [31:0] fixed_remainder = (out_sign_r && div_remainder != 0) ? (~div_remainder + 1) : div_remainder;
  wire [31:0] div_final_result = div_pipe[6].is_rem ? fixed_remainder : fixed_quotient;

  /****************/
  /* MEMORY STAGE */
  /****************/
  always_ff @(posedge clk) begin
      if (rst) memory_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_RESET, alu_result: 0, rs2_data: 0 };
      else if (div_pipe[6].valid) memory_state <= '{ pc: div_pipe[6].pc, insn: div_pipe[6].insn, cycle_status: div_pipe[6].cycle_status, alu_result: div_final_result, rs2_data: 0 };
      else if (is_x_div) memory_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_DIV, alu_result: 0, rs2_data: 0 };
      else memory_state <= '{ pc: execute_state.pc, insn: execute_state.insn, cycle_status: execute_state.cycle_status, alu_result: alu_result, rs2_data: bypassed_rs2_data };
  end

  wire [6:0] m_opcode = memory_state.insn[6:0]; wire [2:0] m_funct3 = memory_state.insn[14:12]; logic [1:0] m_offset; assign m_offset = memory_state.alu_result[1:0];
  
  logic [`REG_SIZE] wm_bypassed_store_data;
  always_comb begin
      wm_bypassed_store_data = memory_state.rs2_data;
      if (writeback_state.cycle_status == CYCLE_NO_STALL && (writeback_state.insn[11:7] != 5'd0) && (writeback_state.insn[11:7] == memory_state.insn[24:20]) && wb_we) begin
          wm_bypassed_store_data = wb_rd_data;
      end
  end

  assign addr_to_dmem = (memory_state.cycle_status == CYCLE_NO_STALL && (m_opcode == OpcodeLoad || m_opcode == OpcodeStore)) ? (memory_state.alu_result & 32'hFFFFFFFC) : 32'd0;
  
  always_comb begin
      store_data_to_dmem = 32'd0; store_we_to_dmem = 4'b0000;
      if (memory_state.cycle_status == CYCLE_NO_STALL && m_opcode == OpcodeStore) begin
          case (m_offset)
              2'b00: store_data_to_dmem = wm_bypassed_store_data;
              2'b01: store_data_to_dmem = {wm_bypassed_store_data[23:0], 8'd0};
              2'b10: store_data_to_dmem = {wm_bypassed_store_data[15:0], 16'd0};
              2'b11: store_data_to_dmem = {wm_bypassed_store_data[7:0], 24'd0};
          endcase

          case (m_funct3)
              3'b000: store_we_to_dmem = 4'b0001 << m_offset; 
              3'b001: store_we_to_dmem = 4'b0011 << m_offset; 
              3'b010: store_we_to_dmem = 4'b1111; 
              default: store_we_to_dmem = 4'b0000;
          endcase
      end
  end

  /*******************/
  /* WRITEBACK STAGE */
  /*******************/
  always_ff @(posedge clk) begin
      if (rst) writeback_state <= '{ pc: 0, insn: 0, cycle_status: CYCLE_RESET, alu_result: 0, load_data: 0 };
      else writeback_state <= '{ pc: memory_state.pc, insn: memory_state.insn, cycle_status: memory_state.cycle_status, alu_result: memory_state.alu_result, load_data: load_data_from_dmem };
  end

  wire [6:0] w_opcode = writeback_state.insn[6:0]; wire [2:0] w_funct3 = writeback_state.insn[14:12];
  
  assign wb_rd = (writeback_state.insn != 0) ? writeback_state.insn[11:7] : 5'd0;
  
  logic [31:0] shifted_load_data;
  always_comb begin
      case(writeback_state.alu_result[1:0])
          2'b00: shifted_load_data = writeback_state.load_data;
          2'b01: shifted_load_data = {8'd0, writeback_state.load_data[31:8]};
          2'b10: shifted_load_data = {16'd0, writeback_state.load_data[31:16]};
          2'b11: shifted_load_data = {24'd0, writeback_state.load_data[31:24]};
      endcase
  end

  always_comb begin
      wb_we = 1'b0;
      if (writeback_state.insn != 0 && writeback_state.cycle_status == CYCLE_NO_STALL) begin
          if (w_opcode == OpcodeLoad || w_opcode == OpcodeRegImm || w_opcode == OpcodeRegReg || w_opcode == OpcodeLui || w_opcode == OpcodeAuipc || w_opcode == OpcodeJal || w_opcode == OpcodeJalr) begin
              wb_we = 1'b1;
          end
      end
      
      wb_rd_data = writeback_state.alu_result; 
      if (writeback_state.cycle_status == CYCLE_NO_STALL && w_opcode == OpcodeLoad) begin
          case (w_funct3)
              3'b000: wb_rd_data = {{24{shifted_load_data[7]}}, shifted_load_data[7:0]};   
              3'b001: wb_rd_data = {{16{shifted_load_data[15]}}, shifted_load_data[15:0]}; 
              3'b010: wb_rd_data = shifted_load_data;                                        
              3'b100: wb_rd_data = {24'd0, shifted_load_data[7:0]};                          
              3'b101: wb_rd_data = {16'd0, shifted_load_data[15:0]};                         
              default: wb_rd_data = 32'd0;
          endcase
      end
  end

  assign trace_completed_pc = (writeback_state.cycle_status == CYCLE_NO_STALL && writeback_state.pc != 0) ? writeback_state.pc : 32'd0;
  assign trace_completed_insn = (writeback_state.cycle_status == CYCLE_NO_STALL && writeback_state.pc != 0) ? writeback_state.insn : 32'd0;
  assign trace_completed_cycle_status = writeback_state.cycle_status;

  assign trace_writeback_pc = trace_completed_pc;
  assign trace_writeback_insn = trace_completed_insn;
  assign trace_writeback_cycle_status = trace_completed_cycle_status;

  assign halt = (writeback_state.cycle_status == CYCLE_NO_STALL && writeback_state.insn == 32'h00000073);

endmodule 

module MemorySingleCycle #(
    parameter int NUM_WORDS = 512
) (
    input wire rst, clk,
    input wire [`REG_SIZE] pc_to_imem,
    output logic [`REG_SIZE] insn_from_imem,
    input wire [`REG_SIZE] addr_to_dmem,
    output logic [`REG_SIZE] load_data_from_dmem,
    input wire [`REG_SIZE] store_data_to_dmem,
    input wire [3:0] store_we_to_dmem
);
  logic [`REG_SIZE] mem_array[NUM_WORDS];
`ifdef SYNTHESIS
  initial begin $readmemh("mem_initial_contents.hex", mem_array); end
`endif
  always @(negedge clk) begin if (!rst) insn_from_imem <= mem_array[pc_to_imem[14:2]]; end
  always @(negedge clk) begin
    if (!rst) begin
      if (store_we_to_dmem[0]) mem_array[addr_to_dmem[14:2]][7:0] <= store_data_to_dmem[7:0];
      if (store_we_to_dmem[1]) mem_array[addr_to_dmem[14:2]][15:8] <= store_data_to_dmem[15:8];
      if (store_we_to_dmem[2]) mem_array[addr_to_dmem[14:2]][23:16] <= store_data_to_dmem[23:16];
      if (store_we_to_dmem[3]) mem_array[addr_to_dmem[14:2]][31:24] <= store_data_to_dmem[31:24];
      load_data_from_dmem <= mem_array[addr_to_dmem[14:2]];
    end
  end
endmodule

module Processor (
    input  wire  clk, rst, output logic halt,
    output wire [`REG_SIZE] trace_completed_pc, output wire [`INSN_SIZE] trace_completed_insn, output cycle_status_e trace_completed_cycle_status
);
  wire [(8*32)-1:0] test_case;
  wire [`INSN_SIZE] insn; wire [`REG_SIZE] pc, addr, load, store; wire [3:0] we;
  wire [`REG_SIZE] dummy_tw_pc; wire [`INSN_SIZE] dummy_tw_insn; cycle_status_e dummy_tw_status;

  MemorySingleCycle #(.NUM_WORDS(8192)) memory (.rst(rst), .clk(clk), .pc_to_imem(pc), .insn_from_imem(insn), .addr_to_dmem(addr), .load_data_from_dmem(load), .store_data_to_dmem (store), .store_we_to_dmem(we));
  DatapathPipelined datapath (.clk(clk), .rst(rst), .pc_to_imem(pc), .insn_from_imem(insn), .addr_to_dmem(addr), .store_data_to_dmem(store), .store_we_to_dmem(we), .load_data_from_dmem(load), .halt(halt), .trace_writeback_pc(dummy_tw_pc), .trace_writeback_insn(dummy_tw_insn), .trace_writeback_cycle_status(dummy_tw_status), .trace_completed_pc(trace_completed_pc), .trace_completed_insn(trace_completed_insn), .trace_completed_cycle_status(trace_completed_cycle_status));
endmodule
