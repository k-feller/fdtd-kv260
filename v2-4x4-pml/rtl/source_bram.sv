`timescale 1ns / 1ps


// this module stores 4096 18 bit values that are the injected value, one
// for each of 4096 time steps, takes up exactly two BRAM blocks. 3 cycles
// of latency because its cascading them together, and just to match the
// URAMs in field_store.
module source_bram
    (
    input logic clk, wr_en,
    input logic [11:0] rd_addr, wr_addr,
    input logic [17:0] wr_data,
    output logic [17:0] rd_data
    );
    
    (* ram_style = "block" *) logic [17:0] bram_block [0:4095];
    
    // read out stages
    logic [17:0] rd_data_s1, rd_data_s2;
    
    always_ff @(posedge clk) begin
        rd_data_s1 <= bram_block[rd_addr];
        rd_data_s2 <= rd_data_s1;
        rd_data <= rd_data_s2;
        
        if(wr_en) bram_block[wr_addr] <= wr_data;
    end
    
    
endmodule
