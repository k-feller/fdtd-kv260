`timescale 1ns / 1ps


// A full URAM primitive, 4096 72 bit words, 3 cycles of read latency for max performance
// WIDTH can be reduced below 72, but will still occupy the same hardware, and given that
// reads and writes occur on every step during calculation, no point in trying to somehow
// squeeze out value from the extra 18 bits when storing the 54 bit field pairs, so in this
// design WIDTH is only reduced for convenience of not padding or slicing the inputs/outputs.
module uram_single #(parameter WIDTH = 72)
    (
    input logic clk, w_en,
    input logic [WIDTH-1:0] wr_data,
    input logic [11:0] wr_addr, rd_addr,
    output logic [WIDTH-1:0] rd_data = '0
    );
    
    (* ram_style = "ultra" *) reg [WIDTH-1:0] uram_block [0:4095];
    
    logic [WIDTH-1:0] rd_data_s1 = '0, rd_data_s2 = '0;
    
    // read
    always_ff @(posedge clk) begin
        // 3 stages latency
        rd_data_s1 <= uram_block[rd_addr];
        rd_data_s2 <= rd_data_s1;
        rd_data <= rd_data_s2;
    end
    
    // write
    always_ff @(posedge clk) begin
        if(w_en) uram_block[wr_addr] <= wr_data;
    end
    
endmodule
