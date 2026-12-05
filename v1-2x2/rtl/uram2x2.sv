`timescale 1ns / 1ps


//A 2x2 group of URAM288 blocks, simple dual port.
//4 cycles of read latency as prescribed by AMD Docs. (2 rows + 2 columns)
//All uses in this design take up the full address space of all 4 blocks
module uram2x2
    (
        input logic clk, w_en,
        input logic [71:0] wr_data,
        input logic [13:0] w_addr, r_addr,
        output logic [71:0] r_data
    );
    
    
    
    (* ram_style = "ultra" *) reg [71:0] ram_block [0:16383];
    
    logic [71:0] r_out, r_out_r, r_out_rr, r_out_rrr;

    assign r_data = r_out_rrr;

    always_ff @(posedge clk) begin

        r_out <= ram_block[r_addr];
        r_out_r <= r_out;
        r_out_rr <= r_out_r;
        r_out_rrr <= r_out_rr;
        
        if(w_en) ram_block[w_addr] <= wr_data;

    end

endmodule
