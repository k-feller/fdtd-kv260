`timescale 1ns / 1ps


//This module takes a 54 bit value and shifts until it exits LENGTH cycles later, with no resets,
//data shifts each clock cycle no matter what.  
//Used for holding the bottom row of field values for use in the sweep across the next row.
//Keep in mind that for Ez values, the pairs stored in each memory address are not directly used here since
//those are vertical pairs, these would be horizontal, so take the second value from all E pairs in the row
//Depending on how the inputs and outputs are registered, LENGTH may need to be adjusted +/- 1 when instantiated.
module srl_54_row #(parameter LENGTH = 128)
    (
    input logic clk,
    input logic [53:0] in,
    output logic [53:0] out
    );
    
    logic [53:0] line_buffer [0:LENGTH - 1];
    
    always_ff @(posedge clk) begin
        line_buffer[0] <= in;
        for(int i = 0; i < LENGTH - 1; i++) begin
            line_buffer[i+1] <= line_buffer[i];
        end
    end
    
    assign out = line_buffer[LENGTH-1];
    
endmodule