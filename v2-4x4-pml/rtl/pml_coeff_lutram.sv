`timescale 1ns / 1ps


// this module is used to make sure synthesis infers LUTRAM, somehow
// it just completely overrode my previous attempt and I can't figure
// out exactly what I did wrong, so I'll just instantiate this module
// instead of trying to make the whole structure and loop over it while
// hoping vivado knows to split it up.
module pml_coeff_lutram
    (
    input  logic clk, wr_en,
    input  logic [2:0] wr_addr, rd_addr,
    input  logic [53:0] wr_data,
    output logic [53:0] rd_data
    );

    (* ram_style = "distributed" *) logic [53:0] mem [0:7];
    always_ff @(posedge clk) if (wr_en) mem[wr_addr] <= wr_data;
    assign rd_data = mem[rd_addr];
    
endmodule
