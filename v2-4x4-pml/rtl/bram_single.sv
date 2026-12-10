`timescale 1ns / 1ps


// 2 cycle latency, single primitive no matter what (512 72b words deep,
// only use 54b for the sole current use (psi)).
module bram_single #(parameter WIDTH = 54)
    (
    input logic clk, rst, wr_en,
    input logic [WIDTH-1:0] wr_data,
    input logic [8:0] wr_addr, rd_addr,
    output logic [WIDTH-1:0] rd_data
    );
    
    (* ram_style = "block" *) logic [WIDTH-1:0] bram_block [0:511];
    
    
    
    // first read out stage
    logic [WIDTH-1:0] rd_data_s1;
    
    always_ff @(posedge clk) begin
        rd_data_s1 <= bram_block[rd_addr];
    end
    
    
    
    // second read out stage (reset is built in to output register hardware)
    always_ff @(posedge clk) begin
        if(rst) rd_data <= 0;
        else rd_data <= rd_data_s1;
    end
    
    
    
    // do write
    always_ff @(posedge clk) begin
        if(wr_en) bram_block[wr_addr] <= wr_data;
    end
    
    
endmodule
