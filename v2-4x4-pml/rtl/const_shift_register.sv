`timescale 1ns / 1ps


// Used to hold the 18 bit constant crammed next to the 54 bits of field values in the field
// URAMs to write back to the same address.
module const_shift_register import fdtd_pkg::*; 
    (
    input logic clk,
    input coef_t coef_in,
    output coef_t coef_out
    );
    
    logic coef_t coef_shift_register [0:(LAT_TOTAL-LAT_URAM-1)];
    
    assign coef_out = coef_shift_register[(LAT_TOTAL-LAT_URAM-1)];
    
    always_ff @(posedge clk) begin
        coef_shift_register[0] <= coef_in;
        for(int i = 0; i < (LAT_TOTAL - LAT_URAM - 1); i++) begin
            coef_shift_register[i+1] <= coef_shift_register[i];
        end
    end
    
endmodule
