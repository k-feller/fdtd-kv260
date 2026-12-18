`timescale 1ns / 1ps


// This module performs the update equations for a given Hx/Hy value, and its associated psi value.
// All inputs arriving on the same edge are for the same cell, no staggering. The updated psi value does
// leave the module as soon as it is calculated, before the updated H value leaves.
// (there are no psi values stored outside of the outer 16 cell boundary, but nothing in this module needs
// to account for that, a = 0 and b = 0 will be fed in from pml_store.)
module h_cell_compute(
    input logic clk,
    // all 27 bit values are 1 sign bit, 1 integer bit, 25 fractional bits
    // e_2 is the higher y index (below) for Hx and the lower x index (left) for Hy
    input logic signed [26:0] e_1, e_2, h_old, psi,
    // da, db are 1 integer bit, 16 fractional. a, b are 17 fractional
    input logic signed [17:0] da, db, a, b,
    // psi_out leaves after 4 stages, h_out leaves after 7
    output logic signed [26:0] h_out, psi_out
    );
    
    
    // stage 1, take the difference on the fabric
    logic signed [26:0] e_diff;
    
    logic signed [26:0] h_old_s1, psi_s1;
    logic signed [17:0] da_s1, db_s1, a_s1, b_s1;
    
    always_ff @(posedge clk) begin
        e_diff <= e_2 - e_1;
        
        h_old_s1 <= h_old; psi_s1 <= psi; da_s1 <= da; db_s1 <= db; a_s1 <= a; b_s1 <= b;
    end
    
    
    
    // stage 2, multiply in the two dsps, register the output so that MREG = 1
    logic signed [45:0] psi_mult;
    
    // needed to add storing e_diff since removal of the total H difference from E version still needs to be replaced by this.
    // a lot of other stuff can be directly removed without equivalent replacements though.
    logic signed [26:0] h_old_s2, e_diff_s2; 
    logic signed [17:0] da_s2, db_s2, a_s2;
    
    always_ff @(posedge clk) begin
        psi_mult <= b_s1 * psi_s1;
        
        h_old_s2 <= h_old_s1; da_s2 <= da_s1; db_s2 <= db_s1; e_diff_s2 <= e_diff; a_s2 <= a_s1;
    end
    
    
    
    // stage 3 added to give first dsp a register to place before the second dsp
    logic signed [45:0] psi_partial, e_a_mult;
    logic signed [26:0] h_old_s3, e_diff_s3; 
    logic signed [17:0] da_s3, db_s3;
    always_ff @(posedge clk) begin
        e_a_mult <= a_s2 * e_diff_s2;
        psi_partial <= psi_mult + 46'sd65536;
        
        h_old_s3 <= h_old_s2; da_s3 <= da_s2; db_s3 <= db_s2; e_diff_s3 <= e_diff_s2;
    end
    
    
    
    // stage 4, do the cascaded add and the post adder rounding constant
    logic signed [45:0] psi_raw;
    
    logic signed [26:0] h_old_s4, e_diff_s4;
    logic signed [17:0] da_s4, db_s4;
    
    always_ff @(posedge clk) begin
        psi_raw <= psi_partial + e_a_mult;
        
        h_old_s4 <= h_old_s3; da_s4 <= da_s3; db_s4 <= db_s3; e_diff_s4 <= e_diff_s3;
    end
    
    
    
    // stage 5, slice up the dsp outputs, completing rounding, then take the corrected difference
    logic signed [26:0] psi_rounded, corrected_diff;
    
    logic signed [26:0] h_old_s5, e_diff_s5;
    logic signed [17:0] da_s5, db_s5;
    
    // 1 integer bit times 0 integer bits, so only 1 in the result (index 42), so just directly keep it
    // with the following 25 fractional bits, as opposed to further down with ez_out where index 42 is an
    // extra integer bit that we need to dump. the tie logic below in conjunction with the 46'sd65536 added
    // last cycle rounds normally, with ties broken to nearest even value.
    logic tie_psi;
    assign tie_psi = (psi_raw[16:0] == 17'b0);
    
    assign psi_rounded = {psi_raw[44], psi_raw[42:18], psi_raw[17] & ~tie_psi};
    
    always_ff @(posedge clk) begin
        psi_out <= psi_rounded;
        
        h_old_s5 <= h_old_s4; da_s5 <= da_s4; db_s5 <= db_s4; e_diff_s5 <= e_diff_s4;  
    end
    
    
    //stage 6 added to do corrected diff to fix timing, later added stage 6, so now just adds some flexibility
    (* shreg_extract = "no" *) logic signed [26:0] h_old_s6;
    logic signed [26:0] e_diff_s6, psi_s6;
    (* shreg_extract = "no" *) logic signed [17:0] da_s6, db_s6;
    
    always_ff @(posedge clk) begin
        e_diff_s6 <= e_diff_s5; psi_s6 <= psi_out;
        
        h_old_s6 <= h_old_s5; da_s6 <= da_s5; db_s6 <= db_s5;
    end
    
    
    //stage 7 added mostly to match e_cell_compute, but will help with timing here too potentially
    (* shreg_extract = "no" *) logic signed [26:0] h_old_s7;
    (* shreg_extract = "no" *) logic signed [17:0] da_s7, db_s7;
    
    always_ff @(posedge clk) begin
        corrected_diff <= e_diff_s6 + psi_s6;
        
        h_old_s7 <= h_old_s6; da_s7 <= da_s6; db_s7 <= db_s6;
    end
    
    
    // stage 8, perform the multiplication in the dsps
    logic signed [45:0] h_mult, e_mult;
    
    always_ff @(posedge clk) begin
        h_mult <= da_s7 * h_old_s7;
        e_mult <= db_s7 * corrected_diff;
    end
    
    
    
    // stage 9, post adding for rounding constant and cascade add the two multiplication results
    logic signed [45:0] h_out_raw;
    
    always_ff @(posedge clk) begin
        h_out_raw <= e_mult + h_mult + 46'sd32768;
    end
    
    
    
    // stage 10, slice up result for final result
    logic tie_h;
    assign tie_h = (h_out_raw[15:0] == 16'b0);
    
    logic signed [26:0] h_out_s10;
    
    always_ff @(posedge clk) begin
        h_out_s10 <= {h_out_raw[44], h_out_raw[41:17], h_out_raw[16] & ~tie_h};
    end
    
    //stage 11 and 12, gives space to reach the URAM input, and matches E compute module
    logic signed [26:0] h_out_s11;
    always_ff @(posedge clk) begin
        h_out_s11 <= h_out_s10;
        h_out <= h_out_s11;
    end
    
    
endmodule
