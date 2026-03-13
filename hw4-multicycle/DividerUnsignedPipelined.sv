/* Ahmed Tharwat Mohamed 52543358 */

`timescale 1ns / 1ns

typedef struct packed {
    logic [31:0] d;
    logic [31:0] r;
    logic [31:0] q;
    logic [31:0] div;
} pipe_stage_t;

module DividerUnsignedPipelined (
    input  wire clk, rst, stall,
    input  wire [31:0] i_dividend,
    input  wire [31:0] i_divisor,
    output logic [31:0] o_remainder,
    output logic [31:0] o_quotient
);

   
    pipe_stage_t pr [8];
    
  
    pipe_stage_t stage_out [8];

    stage4 s0 (
        .i_d(i_dividend),
        .i_div(i_divisor),
        .i_r(32'd0),
        .i_q(32'd0),
        .o_d(stage_out[0].d),
        .o_r(stage_out[0].r),
        .o_q(stage_out[0].q)
    );
    assign stage_out[0].div = i_divisor;

    
    genvar i;
    generate
        for (i = 1; i < 8; i++) begin : gen_stages
            stage4 s (
                .i_d(pr[i].d),
                .i_div(pr[i].div),
                .i_r(pr[i].r),
                .i_q(pr[i].q),
                .o_d(stage_out[i].d),
                .o_r(stage_out[i].r),
                .o_q(stage_out[i].q)
            );
            assign stage_out[i].div = pr[i].div;
        end
    endgenerate

   
    always_ff @(posedge clk) begin
        if (rst) begin
            for (int k = 1; k < 8; k++) begin
                pr[k].d <= 32'd0;
                pr[k].r <= 32'd0;
                pr[k].q <= 32'd0;
                pr[k].div <= 32'd0;
            end
        end
        else if (!stall) begin
            for (int k = 1; k < 8; k++) begin
                pr[k] <= stage_out[k-1];
            end
        end
    end

    assign o_remainder = stage_out[7].r;
    assign o_quotient  = stage_out[7].q;

endmodule

module stage4 (
    input  wire [31:0] i_d, i_div, i_r, i_q,
    output wire [31:0] o_d, o_r, o_q
);
    wire [31:0] d1, r1, q1;
    wire [31:0] d2, r2, q2;
    wire [31:0] d3, r3, q3;

    divu_1iter it0 (.i_dividend(i_d), .i_divisor(i_div), .i_remainder(i_r), .i_quotient(i_q), .o_dividend(d1), .o_remainder(r1), .o_quotient(q1));
    divu_1iter it1 (.i_dividend(d1),  .i_divisor(i_div), .i_remainder(r1),  .i_quotient(q1),  .o_dividend(d2), .o_remainder(r2), .o_quotient(q2));
    divu_1iter it2 (.i_dividend(d2),  .i_divisor(i_div), .i_remainder(r2),  .i_quotient(q2),  .o_dividend(d3), .o_remainder(r3), .o_quotient(q3));
    divu_1iter it3 (.i_dividend(d3),  .i_divisor(i_div), .i_remainder(r3),  .i_quotient(q3),  .o_dividend(o_d),.o_remainder(o_r), .o_quotient(o_q));
endmodule

module divu_1iter (
    input  wire [31:0] i_dividend,
    input  wire [31:0] i_divisor,
    input  wire [31:0] i_remainder,
    input  wire [31:0] i_quotient,
    output logic [31:0] o_dividend,
    output logic [31:0] o_remainder,
    output logic [31:0] o_quotient
);
    logic [31:0] partial_rem;
    always_comb begin
        partial_rem = (i_remainder << 1) | {31'b0, i_dividend[31]};
        if (partial_rem < i_divisor) begin
            o_remainder = partial_rem;
            o_quotient  = i_quotient << 1;
        end else begin
            o_remainder = partial_rem - i_divisor;
            o_quotient  = (i_quotient << 1) | 1;
        end
        o_dividend = i_dividend << 1;
    end
endmodule
