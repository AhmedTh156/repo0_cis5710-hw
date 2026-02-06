`timescale 1ns / 1ps

module gp1(input wire a, b,
           output wire g, p);
   assign g = a & b;
   assign p = a | b;
endmodule

module gp4(input wire [3:0] gin, pin,
           input wire cin,
           output wire gout, pout,
           output wire [2:0] cout);

   assign pout = &pin;

   assign gout = gin[3] | 
                (pin[3] & gin[2]) | 
                (pin[3] & pin[2] & gin[1]) | 
                (pin[3] & pin[2] & pin[1] & gin[0]);

   assign cout[0] = gin[0] | (pin[0] & cin); 
   assign cout[1] = gin[1] | (pin[1] & gin[0]) | (pin[1] & pin[0] & cin);
   assign cout[2] = gin[2] | (pin[2] & gin[1]) | (pin[2] & pin[1] & gin[0]) | (pin[2] & pin[1] & pin[0] & cin);             
endmodule

/** Same as gp4 but for an 8-bit window instead */
module gp8(input wire [7:0] gin, pin,
           input wire cin,
           output wire gout, pout,
           output wire [6:0] cout);

   assign pout = &pin;
   assign gout = gin[7] | (pin[7] & gin[6]) | (pin[7] & pin[6] & gin[5]) | 
                 (pin[7] & pin[6] & pin[5] & gin[4]) | (pin[7] & pin[6] & pin[5] & pin[4] & gin[3]) |
                 (pin[7] & pin[6] & pin[5] & pin[4] & pin[3] & gin[2]) | 
                 (pin[7] & pin[6] & pin[5] & pin[4] & pin[3] & pin[2] & gin[1]) |
                 (pin[7] & pin[6] & pin[5] & pin[4] & pin[3] & pin[2] & pin[1] & gin[0]);

   assign cout[0] = gin[0] | (pin[0] & cin);
   assign cout[1] = gin[1] | (pin[1] & gin[0]) | (pin[1] & pin[0] & cin);
   assign cout[2] = gin[2] | (pin[2] & gin[1]) | (pin[2] & pin[1] & gin[0]) | (pin[2] & pin[1] & pin[0] & cin);
   assign cout[3] = gin[3] | (pin[3] & gin[2]) | (pin[3] & pin[2] & gin[1]) | (pin[3] & pin[2] & pin[1] & gin[0]) | (pin[3] & pin[2] & pin[1] & pin[0] & cin);
   assign cout[4] = gin[4] | (pin[4] & gin[3]) | (pin[4] & pin[3] & gin[2]) | (pin[4] & pin[3] & pin[2] & gin[1]) | (pin[4] & pin[3] & pin[2] & pin[1] & gin[0]) | (pin[4] & pin[3] & pin[2] & pin[1] & pin[0] & cin);
   assign cout[5] = gin[5] | (pin[5] & gin[4]) | (pin[5] & pin[4] & gin[3]) | (pin[5] & pin[4] & pin[3] & gin[2]) | (pin[5] & pin[4] & pin[3] & pin[2] & gin[1]) | (pin[5] & pin[4] & pin[3] & pin[2] & pin[1] & gin[0]) | (pin[5] & pin[4] & pin[3] & pin[2] & pin[1] & pin[0] & cin);
   assign cout[6] = gin[6] | (pin[6] & gin[5]) | (pin[6] & pin[5] & gin[4]) | (pin[6] & pin[5] & pin[4] & gin[3]) | (pin[6] & pin[5] & pin[4] & pin[3] & gin[2]) | (pin[6] & pin[5] & pin[4] & pin[3] & pin[2] & gin[1]) | (pin[6] & pin[5] & pin[4] & pin[3] & pin[2] & pin[1] & gin[0]) | (pin[6] & pin[5] & pin[4] & pin[3] & pin[2] & pin[1] & pin[0] & cin);              

endmodule

module CarryLookaheadAdder
  (input wire [31:0]  a, b,
   input wire         cin,
   output wire [31:0] sum);

   wire [31:0] g_bits, p_bits;
   wire [31:0] carries;
   wire [3:0]  g_8, p_8;
   wire [2:0]  c_inter_8;

   assign carries[0] = cin;

   genvar i;
   generate
      for (i = 0; i < 32; i = i + 1) begin : gp1_gen
         gp1 bit_unit (.a(a[i]), .b(b[i]), .g(g_bits[i]), .p(p_bits[i]));
      end
   endgenerate

   generate
      for (i = 0; i < 4; i = i + 1) begin : gp8_gen
         gp8 group_8 (.gin(g_bits[i*8 +: 8]), .pin(p_bits[i*8 +: 8]), 
                      .cin(carries[i*8]), .gout(g_8[i]), .pout(p_8[i]), 
                      .cout(carries[i*8+1 +: 7]));
      end
   endgenerate

   wire top_g, top_p;
   gp4 top_unit (.gin(g_8), .pin(p_8), .cin(cin), 
                 .gout(top_g), .pout(top_p), .cout(c_inter_8));

   assign carries[8]  = c_inter_8[0];
   assign carries[16] = c_inter_8[1];
   assign carries[24] = c_inter_8[2];

   assign sum = a ^ b ^ carries;              

endmodule
