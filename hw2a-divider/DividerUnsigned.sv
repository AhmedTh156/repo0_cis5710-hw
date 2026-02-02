/* Ahmed Tharwat Mohamed 52543358 */

`timescale 1ns / 1ns

// quotient = dividend / divisor


module DividerOneIter (
    input  wire [31:0] i_dividend,
    input  wire [31:0] i_divisor,
    input  wire [31:0] i_remainder,
    input  wire [31:0] i_quotient,
    output wire [31:0] o_dividend,
    output wire [31:0] o_remainder,
    output wire [31:0] o_quotient
);
  
    wire [31:0] partial_rem;
    assign partial_rem = (i_remainder << 1) | ((i_dividend >> 31) & 32'h1);
    assign o_remainder = (partial_rem < i_divisor) ? partial_rem : (partial_rem - i_divisor);
    assign o_quotient  = (partial_rem < i_divisor) ? (i_quotient << 1) : ((i_quotient << 1) | 32'h1);
    assign o_dividend = i_dividend << 1;

endmodule

module DividerUnsigned (
    input  wire [31:0] i_dividend,
    input  wire [31:0] i_divisor,
    output wire [31:0] o_remainder,
    output wire [31:0] o_quotient
);

    wire [31:0] div_wire [32:0];
    wire [31:0] rem_wire [32:0];
    wire [31:0] quo_wire [32:0];

    assign div_wire[0] = i_dividend;
    assign rem_wire[0] = 32'h0; 
    assign quo_wire[0] = 32'h0; 

    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) 
        begin : gen_divider
            DividerOneIter iter (
                .i_dividend(div_wire[i]),
                .i_divisor(i_divisor),
                .i_remainder(rem_wire[i]),
                .i_quotient(quo_wire[i]),
                .o_dividend(div_wire[i+1]),
                .o_remainder(rem_wire[i+1]),
                .o_quotient(quo_wire[i+1])
            );
        end
    endgenerate

    assign o_quotient  = quo_wire[32];
    assign o_remainder = rem_wire[32];
endmodule

