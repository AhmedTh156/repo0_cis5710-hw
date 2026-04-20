module MyClockGen (
	input_clk_25MHz,
	clk_proc,
	clk_mem,
	locked
);
	input input_clk_25MHz;
	output wire clk_proc;
	output wire clk_mem;
	output wire locked;
	wire clkfb;
	(* FREQUENCY_PIN_CLKI = "25" *) (* FREQUENCY_PIN_CLKOP = "4.16667" *) (* FREQUENCY_PIN_CLKOS = "4.01003" *) (* ICP_CURRENT = "12" *) (* LPF_RESISTOR = "8" *) (* MFG_ENABLE_FILTEROPAMP = "1" *) (* MFG_GMCREF_SEL = "2" *) EHXPLLL #(
		.PLLRST_ENA("DISABLED"),
		.INTFB_WAKE("DISABLED"),
		.STDBY_ENABLE("DISABLED"),
		.DPHASE_SOURCE("DISABLED"),
		.OUTDIVIDER_MUXA("DIVA"),
		.OUTDIVIDER_MUXB("DIVB"),
		.OUTDIVIDER_MUXC("DIVC"),
		.OUTDIVIDER_MUXD("DIVD"),
		.CLKI_DIV(6),
		.CLKOP_ENABLE("ENABLED"),
		.CLKOP_DIV(128),
		.CLKOP_CPHASE(64),
		.CLKOP_FPHASE(0),
		.CLKOS_ENABLE("ENABLED"),
		.CLKOS_DIV(133),
		.CLKOS_CPHASE(97),
		.CLKOS_FPHASE(2),
		.FEEDBK_PATH("INT_OP"),
		.CLKFB_DIV(1)
	) pll_i(
		.RST(1'b0),
		.STDBY(1'b0),
		.CLKI(input_clk_25MHz),
		.CLKOP(clk_proc),
		.CLKOS(clk_mem),
		.CLKFB(clkfb),
		.CLKINTFB(clkfb),
		.PHASESEL0(1'b0),
		.PHASESEL1(1'b0),
		.PHASEDIR(1'b1),
		.PHASESTEP(1'b1),
		.PHASELOADREG(1'b1),
		.PLLWAKESYNC(1'b0),
		.ENCLKOP(1'b0),
		.LOCK(locked)
	);
endmodule
module DividerOneIter (
	i_dividend,
	i_divisor,
	i_remainder,
	i_quotient,
	o_dividend,
	o_remainder,
	o_quotient
);
	input wire [31:0] i_dividend;
	input wire [31:0] i_divisor;
	input wire [31:0] i_remainder;
	input wire [31:0] i_quotient;
	output wire [31:0] o_dividend;
	output wire [31:0] o_remainder;
	output wire [31:0] o_quotient;
	wire [31:0] partial_rem;
	assign partial_rem = (i_remainder << 1) | ((i_dividend >> 31) & 32'h00000001);
	assign o_remainder = (partial_rem < i_divisor ? partial_rem : partial_rem - i_divisor);
	assign o_quotient = (partial_rem < i_divisor ? i_quotient << 1 : (i_quotient << 1) | 32'h00000001);
	assign o_dividend = i_dividend << 1;
endmodule
module DividerUnsigned (
	i_dividend,
	i_divisor,
	o_remainder,
	o_quotient
);
	input wire [31:0] i_dividend;
	input wire [31:0] i_divisor;
	output wire [31:0] o_remainder;
	output wire [31:0] o_quotient;
	wire [31:0] div_wire [32:0];
	wire [31:0] rem_wire [32:0];
	wire [31:0] quo_wire [32:0];
	assign div_wire[0] = i_dividend;
	assign rem_wire[0] = 32'h00000000;
	assign quo_wire[0] = 32'h00000000;
	genvar _gv_i_1;
	generate
		for (_gv_i_1 = 0; _gv_i_1 < 32; _gv_i_1 = _gv_i_1 + 1) begin : gen_divider
			localparam i = _gv_i_1;
			DividerOneIter iter(
				.i_dividend(div_wire[i]),
				.i_divisor(i_divisor),
				.i_remainder(rem_wire[i]),
				.i_quotient(quo_wire[i]),
				.o_dividend(div_wire[i + 1]),
				.o_remainder(rem_wire[i + 1]),
				.o_quotient(quo_wire[i + 1])
			);
		end
	endgenerate
	assign o_quotient = quo_wire[32];
	assign o_remainder = rem_wire[32];
endmodule
module gp1 (
	a,
	b,
	g,
	p
);
	input wire a;
	input wire b;
	output wire g;
	output wire p;
	assign g = a & b;
	assign p = a | b;
endmodule
module gp4 (
	gin,
	pin,
	cin,
	gout,
	pout,
	cout
);
	input wire [3:0] gin;
	input wire [3:0] pin;
	input wire cin;
	output wire gout;
	output wire pout;
	output wire [2:0] cout;
	assign pout = &pin;
	assign gout = ((gin[3] | (pin[3] & gin[2])) | ((pin[3] & pin[2]) & gin[1])) | (((pin[3] & pin[2]) & pin[1]) & gin[0]);
	assign cout[0] = gin[0] | (pin[0] & cin);
	assign cout[1] = (gin[1] | (pin[1] & gin[0])) | ((pin[1] & pin[0]) & cin);
	assign cout[2] = ((gin[2] | (pin[2] & gin[1])) | ((pin[2] & pin[1]) & gin[0])) | (((pin[2] & pin[1]) & pin[0]) & cin);
endmodule
module gp8 (
	gin,
	pin,
	cin,
	gout,
	pout,
	cout
);
	input wire [7:0] gin;
	input wire [7:0] pin;
	input wire cin;
	output wire gout;
	output wire pout;
	output wire [6:0] cout;
	assign pout = &pin;
	assign gout = ((((((gin[7] | (pin[7] & gin[6])) | ((pin[7] & pin[6]) & gin[5])) | (((pin[7] & pin[6]) & pin[5]) & gin[4])) | ((((pin[7] & pin[6]) & pin[5]) & pin[4]) & gin[3])) | (((((pin[7] & pin[6]) & pin[5]) & pin[4]) & pin[3]) & gin[2])) | ((((((pin[7] & pin[6]) & pin[5]) & pin[4]) & pin[3]) & pin[2]) & gin[1])) | (((((((pin[7] & pin[6]) & pin[5]) & pin[4]) & pin[3]) & pin[2]) & pin[1]) & gin[0]);
	assign cout[0] = gin[0] | (pin[0] & cin);
	assign cout[1] = (gin[1] | (pin[1] & gin[0])) | ((pin[1] & pin[0]) & cin);
	assign cout[2] = ((gin[2] | (pin[2] & gin[1])) | ((pin[2] & pin[1]) & gin[0])) | (((pin[2] & pin[1]) & pin[0]) & cin);
	assign cout[3] = (((gin[3] | (pin[3] & gin[2])) | ((pin[3] & pin[2]) & gin[1])) | (((pin[3] & pin[2]) & pin[1]) & gin[0])) | ((((pin[3] & pin[2]) & pin[1]) & pin[0]) & cin);
	assign cout[4] = ((((gin[4] | (pin[4] & gin[3])) | ((pin[4] & pin[3]) & gin[2])) | (((pin[4] & pin[3]) & pin[2]) & gin[1])) | ((((pin[4] & pin[3]) & pin[2]) & pin[1]) & gin[0])) | (((((pin[4] & pin[3]) & pin[2]) & pin[1]) & pin[0]) & cin);
	assign cout[5] = (((((gin[5] | (pin[5] & gin[4])) | ((pin[5] & pin[4]) & gin[3])) | (((pin[5] & pin[4]) & pin[3]) & gin[2])) | ((((pin[5] & pin[4]) & pin[3]) & pin[2]) & gin[1])) | (((((pin[5] & pin[4]) & pin[3]) & pin[2]) & pin[1]) & gin[0])) | ((((((pin[5] & pin[4]) & pin[3]) & pin[2]) & pin[1]) & pin[0]) & cin);
	assign cout[6] = ((((((gin[6] | (pin[6] & gin[5])) | ((pin[6] & pin[5]) & gin[4])) | (((pin[6] & pin[5]) & pin[4]) & gin[3])) | ((((pin[6] & pin[5]) & pin[4]) & pin[3]) & gin[2])) | (((((pin[6] & pin[5]) & pin[4]) & pin[3]) & pin[2]) & gin[1])) | ((((((pin[6] & pin[5]) & pin[4]) & pin[3]) & pin[2]) & pin[1]) & gin[0])) | (((((((pin[6] & pin[5]) & pin[4]) & pin[3]) & pin[2]) & pin[1]) & pin[0]) & cin);
endmodule
module CarryLookaheadAdder (
	a,
	b,
	cin,
	sum
);
	input wire [31:0] a;
	input wire [31:0] b;
	input wire cin;
	output wire [31:0] sum;
	wire [31:0] g_bits;
	wire [31:0] p_bits;
	wire [31:0] carries;
	wire [3:0] g_8;
	wire [3:0] p_8;
	wire [2:0] c_inter_8;
	assign carries[0] = cin;
	genvar _gv_i_2;
	generate
		for (_gv_i_2 = 0; _gv_i_2 < 32; _gv_i_2 = _gv_i_2 + 1) begin : gp1_gen
			localparam i = _gv_i_2;
			gp1 bit_unit(
				.a(a[i]),
				.b(b[i]),
				.g(g_bits[i]),
				.p(p_bits[i])
			);
		end
		for (_gv_i_2 = 0; _gv_i_2 < 4; _gv_i_2 = _gv_i_2 + 1) begin : gp8_gen
			localparam i = _gv_i_2;
			gp8 group_8(
				.gin(g_bits[i * 8+:8]),
				.pin(p_bits[i * 8+:8]),
				.cin(carries[i * 8]),
				.gout(g_8[i]),
				.pout(p_8[i]),
				.cout(carries[(i * 8) + 1+:7])
			);
		end
	endgenerate
	wire top_g;
	wire top_p;
	gp4 top_unit(
		.gin(g_8),
		.pin(p_8),
		.cin(cin),
		.gout(top_g),
		.pout(top_p),
		.cout(c_inter_8)
	);
	assign carries[8] = c_inter_8[0];
	assign carries[16] = c_inter_8[1];
	assign carries[24] = c_inter_8[2];
	assign sum = (a ^ b) ^ carries;
endmodule
module RegFile (
	rd,
	rd_data,
	rs1,
	rs1_data,
	rs2,
	rs2_data,
	clk,
	we,
	rst
);
	input wire [4:0] rd;
	input wire [31:0] rd_data;
	input wire [4:0] rs1;
	output wire [31:0] rs1_data;
	input wire [4:0] rs2;
	output wire [31:0] rs2_data;
	input wire clk;
	input wire we;
	input wire rst;
	localparam signed [31:0] NumRegs = 32;
	reg [31:0] regs [0:31];
	assign rs1_data = (rs1 == 5'd0 ? 32'd0 : regs[rs1]);
	assign rs2_data = (rs2 == 5'd0 ? 32'd0 : regs[rs2]);
	always @(posedge clk)
		if (rst) begin : sv2v_autoblock_1
			reg signed [31:0] i;
			for (i = 0; i < NumRegs; i = i + 1)
				regs[i] <= 32'd0;
		end
		else if (we && (rd != 5'd0))
			regs[rd] <= rd_data;
endmodule
module DatapathSingleCycle (
	clk,
	rst,
	halt,
	pc_to_imem,
	insn_from_imem,
	addr_to_dmem,
	load_data_from_dmem,
	store_data_to_dmem,
	store_we_to_dmem,
	trace_completed_pc,
	trace_completed_insn,
	trace_completed_cycle_status
);
	reg _sv2v_0;
	input wire clk;
	input wire rst;
	output reg halt;
	output wire [31:0] pc_to_imem;
	input wire [31:0] insn_from_imem;
	output reg [31:0] addr_to_dmem;
	input wire [31:0] load_data_from_dmem;
	output reg [31:0] store_data_to_dmem;
	output reg [3:0] store_we_to_dmem;
	output wire [31:0] trace_completed_pc;
	output wire [31:0] trace_completed_insn;
	output wire [31:0] trace_completed_cycle_status;
	reg [31:0] pcCurrent;
	assign trace_completed_pc = pcCurrent;
	assign trace_completed_insn = insn_from_imem;
	assign trace_completed_cycle_status = 32'd1;
	wire [6:0] insn_funct7;
	wire [4:0] insn_rs2;
	wire [4:0] insn_rs1;
	wire [2:0] insn_funct3;
	wire [4:0] insn_rd;
	wire [6:0] insn_opcode;
	assign {insn_funct7, insn_rs2, insn_rs1, insn_funct3, insn_rd, insn_opcode} = insn_from_imem;
	wire [11:0] imm_i = insn_from_imem[31:20];
	wire [4:0] imm_shamt = insn_from_imem[24:20];
	wire [11:0] imm_s;
	assign imm_s[11:5] = insn_funct7;
	assign imm_s[4:0] = insn_rd;
	wire [12:0] imm_b;
	assign {imm_b[12], imm_b[10:5]} = insn_funct7;
	assign {imm_b[4:1], imm_b[11]} = insn_rd;
	assign imm_b[0] = 1'b0;
	wire [20:0] imm_j;
	assign {imm_j[20], imm_j[10:1], imm_j[11], imm_j[19:12], imm_j[0]} = {insn_from_imem[31:12], 1'b0};
	wire [31:0] imm_i_sext = {{20 {imm_i[11]}}, imm_i[11:0]};
	wire [31:0] imm_s_sext = {{20 {imm_s[11]}}, imm_s[11:0]};
	wire [31:0] imm_b_sext = {{19 {imm_b[12]}}, imm_b[12:0]};
	wire [31:0] imm_j_sext = {{11 {imm_j[20]}}, imm_j[20:0]};
	wire [31:0] imm_u = {insn_from_imem[31:12], 12'b000000000000};
	localparam [6:0] OpLoad = 7'b0000011;
	localparam [6:0] OpStore = 7'b0100011;
	localparam [6:0] OpBranch = 7'b1100011;
	localparam [6:0] OpJalr = 7'b1100111;
	localparam [6:0] OpJal = 7'b1101111;
	localparam [6:0] OpRegImm = 7'b0010011;
	localparam [6:0] OpRegReg = 7'b0110011;
	localparam [6:0] OpEnviron = 7'b1110011;
	localparam [6:0] OpAuipc = 7'b0010111;
	localparam [6:0] OpLui = 7'b0110111;
	wire insn_ecall = (insn_opcode == OpEnviron) && (insn_from_imem[31:7] == 25'd0);
	wire insn_sub = ((insn_opcode == OpRegReg) && (insn_from_imem[14:12] == 3'b000)) && (insn_from_imem[31:25] == 7'b0100000);
	wire insn_srai = ((insn_opcode == OpRegImm) && (insn_from_imem[14:12] == 3'b101)) && (insn_from_imem[31:25] == 7'b0100000);
	wire insn_sra = ((insn_opcode == OpRegReg) && (insn_from_imem[14:12] == 3'b101)) && (insn_from_imem[31:25] == 7'b0100000);
	reg [31:0] pcNext;
	always @(posedge clk)
		if (rst)
			pcCurrent <= 32'd0;
		else
			pcCurrent <= pcNext;
	assign pc_to_imem = pcCurrent;
	reg [31:0] cycles_current;
	reg [31:0] num_insns_current;
	always @(posedge clk)
		if (rst) begin
			cycles_current <= 0;
			num_insns_current <= 0;
		end
		else begin
			cycles_current <= cycles_current + 1;
			if (!rst)
				num_insns_current <= num_insns_current + 1;
		end
	wire [31:0] rs1_data;
	wire [31:0] rs2_data;
	reg reg_we;
	reg [31:0] rd_data;
	RegFile rf(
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
	reg [31:0] cla_a;
	reg [31:0] cla_b;
	reg cla_cin;
	wire [31:0] cla_sum;
	CarryLookaheadAdder cla(
		.a(cla_a),
		.b(cla_b),
		.cin(cla_cin),
		.sum(cla_sum)
	);
	wire signed [64:0] product_signed;
	wire signed [64:0] product_su;
	wire [63:0] product_unsigned;
	assign product_signed = $signed(rs1_data) * $signed(rs2_data);
	assign product_su = $signed(rs1_data) * $signed({1'b0, rs2_data});
	assign product_unsigned = rs1_data * rs2_data;
	wire rs1_is_neg;
	wire rs2_is_neg;
	wire [31:0] rs1_abs;
	wire [31:0] rs2_abs;
	assign rs1_is_neg = rs1_data[31];
	assign rs2_is_neg = rs2_data[31];
	assign rs1_abs = (rs1_is_neg ? ~rs1_data + 1'b1 : rs1_data);
	assign rs2_abs = (rs2_is_neg ? ~rs2_data + 1'b1 : rs2_data);
	reg [31:0] div_dividend;
	reg [31:0] div_divisor;
	wire [31:0] div_quotient;
	wire [31:0] div_remainder;
	DividerUnsigned divider(
		.i_dividend(div_dividend),
		.i_divisor(div_divisor),
		.o_quotient(div_quotient),
		.o_remainder(div_remainder)
	);
	wire [31:0] div_quotient_signed;
	wire [31:0] div_remainder_signed;
	wire q_is_neg;
	wire r_is_neg;
	assign q_is_neg = rs1_is_neg ^ rs2_is_neg;
	assign r_is_neg = rs1_is_neg;
	assign div_quotient_signed = (q_is_neg ? ~div_quotient + 1'b1 : div_quotient);
	assign div_remainder_signed = (r_is_neg ? ~div_remainder + 1'b1 : div_remainder);
	always @(*) begin
		if (_sv2v_0)
			;
		if ((insn_funct3 == 3'b101) || (insn_funct3 == 3'b111)) begin
			div_dividend = rs1_data;
			div_divisor = rs2_data;
		end
		else begin
			div_dividend = rs1_abs;
			div_divisor = rs2_abs;
		end
	end
	reg take_branch;
	reg is_jump;
	reg [31:0] jump_target;
	reg [31:0] mem_addr;
	reg [1:0] mem_offset;
	reg [31:0] shifted_load_data;
	always @(*) begin
		if (_sv2v_0)
			;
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
				jump_target = (rs1_data + imm_i_sext) & 32'hfffffffe;
			end
			OpLoad: begin
				reg_we = 1'b1;
				mem_addr = rs1_data + imm_i_sext;
				addr_to_dmem = {mem_addr[31:2], 2'b00};
				mem_offset = mem_addr[1:0];
				shifted_load_data = load_data_from_dmem >> ({3'b000, mem_offset} * 8);
				case (insn_funct3)
					3'b000: rd_data = {{24 {shifted_load_data[7]}}, shifted_load_data[7:0]};
					3'b001: rd_data = {{16 {shifted_load_data[15]}}, shifted_load_data[15:0]};
					3'b010: rd_data = shifted_load_data;
					3'b100: rd_data = {24'd0, shifted_load_data[7:0]};
					3'b101: rd_data = {16'd0, shifted_load_data[15:0]};
					default:
						;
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
					default:
						;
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
					3'b010: rd_data = ($signed(rs1_data) < $signed(imm_i_sext) ? 32'd1 : 32'd0);
					3'b011: rd_data = (rs1_data < imm_i_sext ? 32'd1 : 32'd0);
					3'b100: rd_data = rs1_data ^ imm_i_sext;
					3'b101:
						if (insn_srai)
							rd_data = $signed(rs1_data) >>> imm_shamt;
						else
							rd_data = rs1_data >> imm_shamt;
					3'b110: rd_data = rs1_data | imm_i_sext;
					3'b111: rd_data = rs1_data & imm_i_sext;
					default:
						;
				endcase
			end
			OpBranch:
				case (insn_funct3)
					3'b000: take_branch = rs1_data == rs2_data;
					3'b001: take_branch = rs1_data != rs2_data;
					3'b100: take_branch = $signed(rs1_data) < $signed(rs2_data);
					3'b101: take_branch = $signed(rs1_data) >= $signed(rs2_data);
					3'b110: take_branch = rs1_data < rs2_data;
					3'b111: take_branch = rs1_data >= rs2_data;
					default:
						;
				endcase
			OpRegReg: begin
				reg_we = 1'b1;
				if (insn_funct7 == 7'd1)
					case (insn_funct3)
						3'b000: rd_data = product_unsigned[31:0];
						3'b001: rd_data = product_signed[63:32];
						3'b010: rd_data = product_su[63:32];
						3'b011: rd_data = product_unsigned[63:32];
						3'b100:
							if (rs2_data == 32'd0)
								rd_data = 32'hffffffff;
							else if ((rs1_data == 32'h80000000) && (rs2_data == 32'hffffffff))
								rd_data = 32'h80000000;
							else
								rd_data = div_quotient_signed;
						3'b101:
							if (rs2_data == 32'd0)
								rd_data = 32'hffffffff;
							else
								rd_data = div_quotient;
						3'b110:
							if (rs2_data == 32'd0)
								rd_data = rs1_data;
							else if ((rs1_data == 32'h80000000) && (rs2_data == 32'hffffffff))
								rd_data = 32'd0;
							else
								rd_data = div_remainder_signed;
						3'b111:
							if (rs2_data == 32'd0)
								rd_data = rs1_data;
							else
								rd_data = div_remainder;
						default:
							;
					endcase
				else
					case (insn_funct3)
						3'b000: begin
							cla_a = rs1_data;
							cla_b = (insn_sub ? ~rs2_data : rs2_data);
							cla_cin = (insn_sub ? 1'b1 : 1'b0);
							rd_data = cla_sum;
						end
						3'b001: rd_data = rs1_data << rs2_data[4:0];
						3'b010: rd_data = ($signed(rs1_data) < $signed(rs2_data) ? 32'd1 : 32'd0);
						3'b011: rd_data = (rs1_data < rs2_data ? 32'd1 : 32'd0);
						3'b100: rd_data = rs1_data ^ rs2_data;
						3'b101:
							if (insn_sra)
								rd_data = $signed(rs1_data) >>> rs2_data[4:0];
							else
								rd_data = rs1_data >> rs2_data[4:0];
						3'b110: rd_data = rs1_data | rs2_data;
						3'b111: rd_data = rs1_data & rs2_data;
						default:
							;
					endcase
			end
			OpEnviron:
				if (insn_ecall)
					halt = 1'b1;
			default:
				;
		endcase
		if (is_jump)
			pcNext = jump_target;
		else if (take_branch)
			pcNext = pcCurrent + imm_b_sext;
		else
			pcNext = pcCurrent + 32'd4;
	end
	initial _sv2v_0 = 0;
endmodule
module MemorySingleCycle (
	rst,
	clock_mem,
	pc_to_imem,
	insn_from_imem,
	addr_to_dmem,
	load_data_from_dmem,
	store_data_to_dmem,
	store_we_to_dmem
);
	reg _sv2v_0;
	parameter signed [31:0] NUM_WORDS = 512;
	input wire rst;
	input wire clock_mem;
	input wire [31:0] pc_to_imem;
	output reg [31:0] insn_from_imem;
	input wire [31:0] addr_to_dmem;
	output reg [31:0] load_data_from_dmem;
	input wire [31:0] store_data_to_dmem;
	input wire [3:0] store_we_to_dmem;
	reg [31:0] mem_array [0:NUM_WORDS - 1];
	initial $readmemh("mem_initial_contents.hex", mem_array);
	always @(*)
		if (_sv2v_0)
			;
	localparam signed [31:0] AddrMsb = $clog2(NUM_WORDS) + 1;
	localparam signed [31:0] AddrLsb = 2;
	always @(posedge clock_mem)
		if (rst)
			insn_from_imem <= 32'h00000013;
		else
			insn_from_imem <= mem_array[{pc_to_imem[AddrMsb:AddrLsb]}];
	always @(negedge clock_mem)
		if (rst)
			;
		else begin
			if (store_we_to_dmem[0])
				mem_array[addr_to_dmem[AddrMsb:AddrLsb]][7:0] <= store_data_to_dmem[7:0];
			if (store_we_to_dmem[1])
				mem_array[addr_to_dmem[AddrMsb:AddrLsb]][15:8] <= store_data_to_dmem[15:8];
			if (store_we_to_dmem[2])
				mem_array[addr_to_dmem[AddrMsb:AddrLsb]][23:16] <= store_data_to_dmem[23:16];
			if (store_we_to_dmem[3])
				mem_array[addr_to_dmem[AddrMsb:AddrLsb]][31:24] <= store_data_to_dmem[31:24];
			load_data_from_dmem <= mem_array[{addr_to_dmem[AddrMsb:AddrLsb]}];
		end
	initial _sv2v_0 = 0;
endmodule
`default_nettype none
module SystemResourceCheck (
	external_clk_25MHz,
	btn,
	led
);
	input wire external_clk_25MHz;
	input wire [6:0] btn;
	output wire [7:0] led;
	wire clk_proc;
	wire clk_mem;
	wire clk_locked;
	MyClockGen clock_gen(
		.input_clk_25MHz(external_clk_25MHz),
		.clk_proc(clk_proc),
		.clk_mem(clk_mem),
		.locked(clk_locked)
	);
	wire [31:0] pc_to_imem;
	wire [31:0] insn_from_imem;
	wire [31:0] mem_data_addr;
	wire [31:0] mem_data_loaded_value;
	wire [31:0] mem_data_to_write;
	wire [3:0] mem_data_we;
	MemorySingleCycle #(.NUM_WORDS(128)) memory(
		.rst(!clk_locked),
		.clock_mem(clk_mem),
		.pc_to_imem(pc_to_imem),
		.insn_from_imem(insn_from_imem),
		.addr_to_dmem(mem_data_addr),
		.load_data_from_dmem(mem_data_loaded_value),
		.store_data_to_dmem(mem_data_to_write),
		.store_we_to_dmem(mem_data_we)
	);
	DatapathSingleCycle datapath(
		.clk(clk_proc),
		.rst(!clk_locked),
		.pc_to_imem(pc_to_imem),
		.insn_from_imem(insn_from_imem),
		.addr_to_dmem(mem_data_addr),
		.store_data_to_dmem(mem_data_to_write),
		.store_we_to_dmem(mem_data_we),
		.load_data_from_dmem(mem_data_loaded_value),
		.halt(led[0])
	);
endmodule