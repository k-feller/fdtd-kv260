`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/25/2026 11:25:00 AM
// Design Name: 
// Module Name: shift_register
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

//intention with this module is to be used in stencil_window to store the row of H/E values, unlike in the previous design,
//data will enter this module aligned with when it moves to compute_array (previously it moved in from that output, so on
//the next edge). So this one needs to be one longer for the same purpose.
module shift_register #(parameter WIDTH = 54, parameter DEPTH = 64)
    (
    input logic clk, rst,
    input logic [WIDTH-1:0] data_in,
    output logic [WIDTH-1:0] data_out = '0
    );
    
    logic [WIDTH-1:0] srls [0:DEPTH-1] = '{default: '0};
    
    always_ff @(posedge clk) begin
        srls[DEPTH-1] <= data_in;
        
        for(int i = 0; i < DEPTH - 1; i++) begin
            srls[i] <= srls[i+1];
        end
        
        if(rst) data_out <= 0;
        else data_out <= srls[0];
    end
    
endmodule
