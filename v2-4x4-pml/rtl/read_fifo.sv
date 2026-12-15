`timescale 1ns / 1ps


// this fifo buffer is used to make sure external read data
// always has a place to go, even when the downstream is
// blocked. read_control keeps track of how full this module
// is to decide whether it needs to pause asking the URAMs for
// data. (If the latency from URAMs to here is larger than the
// remaining space here then the design breaks). 
// currently making it 16 deep because for the 10 cycles of
// read latency right now, don't expect that number to increase
// but if it does can change this to 32 deep.
module read_fifo #(DEPTH = 16)
    (
    input logic clk, wr_en,
    input logic clear, //used to reset this module if PS side aborts somehow,
                       //in normal operation doesn't need to be asserted since 
                       //the pointers will always match after a proper read
    input logic [53:0] wr_data,
    output logic rd_valid,
    input logic rd_en,
    output logic [53:0] rd_data
    );
    
    // not making same mistake as with pml coefficients, just going to force LUTRAM
    (* ram_style = "distributed" *) logic [53:0] buffer [0:DEPTH-1];
    
    //pointers 1 wider so can tell difference between empty and full
    logic [$clog2(DEPTH):0] wr_pointer = '0, rd_pointer = '0;
    
    //valid as long as there is data inside (top bit needed here)
    assign rd_valid = (wr_pointer != rd_pointer);
    //again, top bit not needed since the bottom bits represent the actual position
    //async, again so I don't screw up putting it in LUTRAMs properly
    assign rd_data  = buffer[rd_pointer[$clog2(DEPTH)-1:0]];
    
    always_ff @(posedge clk) begin
        if (clear) begin
            wr_pointer <= '0;
            rd_pointer <= '0;
        end
        else begin
            if (wr_en) begin
                buffer[wr_pointer[$clog2(DEPTH)-1:0]] <= wr_data;
                wr_pointer <= wr_pointer + 1;
            end
            if (rd_en && rd_valid) rd_pointer <= rd_pointer + 1;
        end
    end
    
endmodule
