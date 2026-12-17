`timescale 1ns / 1ps


// this module stores 4096 4 bit values, each bit represents one of the 4
// sources and whether it applies in the specific 1/16 cells represented by
// each instance of this module for each of the 4096 4x4 chunks of the 256x256 grid
// 3 cycles of read latency to match the URAMs and source value BRAMs in field_store,
// can cut one if needed should take up half a BRAM block, if vivado wants it should
// be able to put two next to each other.
module source_mask_bram
    (
    input logic clk, wr_en,
    input logic [11:0] rd_addr, wr_addr,
    input logic [3:0] wr_data,
    output logic [3:0] rd_data
    );
    
    (* ram_style = "block" *) logic [3:0] bram_block [0:4095];
    
    // read out stages
    logic [3:0] rd_data_s1, rd_data_s2;
    
    always_ff @(posedge clk) begin
        rd_data_s1 <= bram_block[rd_addr];
        rd_data_s2 <= rd_data_s1;
        rd_data <= rd_data_s2;
        
        if(wr_en) bram_block[wr_addr] <= wr_data;
    end
endmodule
