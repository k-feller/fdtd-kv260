`timescale 1ns / 1ps


//while this module is very similar to the E field version and the E field version could
//easily be purposed to run these calculations, the extra routing and multiplexing to get
//the data to the right spots is almost certainly not worth saving 2 dsp slices.

//VERY IMPORTANT: for calculating Hy, e_2 must be the lower x, e_1 the higher x position, so e_2 is the cell to the left.
//For calculating Hx, e_2 must be the higher y, e_1 the lower y position, so e_2 is the cell below, e_1 above.
module h_field_compute
    (
    input logic clk,
    input logic signed [26:0] e_1, e_2, h_old,
    input logic signed [17:0] ca, cb,
    output logic signed [26:0] h_out
    );
    
    
    logic signed [26:0] e_diff, h_old_r;
    logic signed [17:0] ca_r, cb_r;
    logic signed [44:0] h_mult, e_mult;
    logic signed [45:0] he_add;
    
    assign he_add = h_mult + e_mult + 46'sd32768;
    
    logic tie;
    assign tie = (he_add[15:0] == 16'b0);
    
    always_ff @(posedge clk) begin
        //first pipeline stage
        e_diff <= e_2 - e_1;
        h_old_r <= h_old;
        ca_r <= ca;
        cb_r <= cb;
        
        //second stage
        h_mult <= e_diff * cb_r;
        e_mult <= h_old_r * ca_r;
        
        //third stage
        //make sure synthesizer uses post-adder of DSP correctly
        h_out <= {he_add[44], he_add[41:17], he_add[16] & ~tie};
        //uncomment above for main code, below is for testing truncations
        //h_out <= {he_add_rounded[44], he_add_rounded[41:16]};
    end
    
    
    //truncation test stuff still.
    //logic signed [45:0] he_add_rounded;
    //assign he_add_rounded = he_add + ((he_add[15] & he_add[44]) ? 46'sd65535 : 46'sd0);
    
endmodule