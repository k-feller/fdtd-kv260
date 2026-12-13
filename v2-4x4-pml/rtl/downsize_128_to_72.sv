`timescale 1ns / 1ps


// Part of AXI chain, streams 128 bit values from upstream and sends 72 bits
// every cycle, no stopping. rst used by formatter downstream when done streaming
// not really sure about the timing theres a path going from input to output
// with no registers in between.
module downsize_128_to_72
    (
    // upstream with 128 bit data coming in, already clock converted
    input logic clk,
    input logic [127:0] s_tdata,
    input logic s_tvalid,
    output logic s_tready,
    
    // downstream with formatter
    input logic rst,
    output logic [71:0] m_tdata,
    output logic m_tvalid
    );
    
    logic [191:0] buffer;
    logic [4:0] bytes_inside;
    
    //always send data down if available
    assign m_tvalid = (bytes_inside >= 9);
    assign m_tdata = buffer[71:0];

    always_comb begin
        if(bytes_inside < 18) s_tready = 1;
        else s_tready = 0;
    end
    
    
    logic in, out;
    assign in = s_tready && s_tvalid;
    assign out = m_tvalid;
    
    //increment bytes_inside depending on if data enters or leaves
    always_ff @(posedge clk) begin
        if(rst) bytes_inside <= 0;
        else if(in && out) bytes_inside <= bytes_inside + 7;
        else if(in) bytes_inside <= bytes_inside + 16;
        else if(out) bytes_inside <= bytes_inside - 9;
    end
    
    
    logic [191:0] next_out;
    logic [191:0] next_in;
    logic [191:0] next_in_and_out;

    always_comb begin
        //if data leaves shift down 9 bytes
        next_in = buffer;
        next_out = buffer >> 72;
        next_in_and_out = buffer >> 72;
        
        
        //override with input data
        for (int p = 0; p <= 8; p++) begin
            if (bytes_inside == p) next_in [8*p +: 128] = s_tdata;
            if (bytes_inside == p + 9) next_in_and_out[8*p +: 128] = s_tdata;
        end
    end

    always_ff @(posedge clk) begin
        case ({in, out})
            2'b00: buffer <= buffer;
            2'b01: buffer <= next_out;
            2'b10: buffer <= next_in;
            2'b11: buffer <= next_in_and_out;
        endcase
    end
    
endmodule
