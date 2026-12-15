`timescale 1ns / 1ps


// This module takes the 54 bit read outputs from the fifo
// and packs them back into 128 bit beats. (basically the
// opposite of downsize_128_to_72, although this module differs
// in that it doesn't assume anything about either end). never
// tries to bring in data from upstream at the same edge as sending
// data downstream, since downstream is expected to be a lot slower.
module upsize_54_to_128 #(parameter int TOTAL_BEATS = 41472) //24*54*4096/128
    (
    //rst needs to be used at the start of the sequence
    input logic clk, rst,
    input logic [53:0] s_tdata,
    input logic s_tvalid,
    output logic s_tready,
    output logic [127:0] m_tdata,
    output logic m_tvalid,
    input logic m_tready,
    output logic m_tlast
    );

    // buffer smaller than in downsizer, at the minimum size to hold 126 bits (can't be odd)
    // and still be able to load in the next 54 bits to fill the final 2 bits of the beat
    // probably going to run the DMA clock much slower so I'm keeping this simpler by
    // never reading and writing at the same time.
    logic [179:0] buffer;
    logic [7:0] bits_inside;
    
    assign m_tvalid = (bits_inside >= 128);
    assign m_tdata  = buffer[127:0];
    
    // space for 54 more bits
    always_comb begin
        if(bits_inside <= 126) s_tready = 1;
        else s_tready = 0;
    end
    
    // same as downsize except no assumption that can always write downstream
    logic in, out;
    assign in  = s_tvalid && s_tready;
    assign out = m_tvalid && m_tready;
    
    // last beat logic
    logic [$clog2(TOTAL_BEATS)-1:0] beats = '0;
    assign m_tlast = (beats == TOTAL_BEATS - 1);
    

    always_ff @(posedge clk) begin
        //these two will never conflict
        if(in) buffer[bits_inside +: 54] <= s_tdata;
        if(out) buffer <= buffer >> 128;
    end
    
    always_ff @(posedge clk) begin
        if(rst) begin
            beats <= 0;
            bits_inside <= 0;
        end
        else begin
            if(out) begin
                beats <= beats + 1;
                bits_inside <= bits_inside - 128;
            end
            if(in) bits_inside <= bits_inside + 54;
        end
    end
    
endmodule
