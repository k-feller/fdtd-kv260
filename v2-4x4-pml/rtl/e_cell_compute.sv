`timescale 1ns / 1ps


// This module performs the update equations for a given Ez value, and its associated psi value.
// All inputs arriving on the same edge are for the same cell, no staggering. The updated psi value does
// leave the module as soon as it is calculated, before the updated H value leaves.
// (there are no psi values stored outside of the outer 16 cell boundary, but nothing in this module needs
// to account for that, a = 0 and b = 0 will be fed in from pml_store.)
// a_x, b_x are nonzero for the left and right bounds as per the equations (multiplies by Hy difference)
// this might be useful to resolve confusing naming outside this module where hx and hy may apply to the
// opposite.
module e_cell_compute import fdtd_pkg::*;
    (
    input logic clk,
    // all 27 bit values are 1 sign bit, 1 integer bit, 25 fractional bits
    input logic signed [26:0] hx_t, hx_b, hy_l, hy_r, ez_old, psi_x, psi_y,
    // ca, cb are 1 integer bit, 16 fractional. a, b are 17 fractional
    input logic signed [17:0] ca, cb, a_x, b_x, a_y, b_y,
    // psi_out leaves after 4 stages, ez_out leaves after 7
    output logic signed [26:0] ez_out, psi_x_out, psi_y_out,
    
    input e_sources_t source_values,
    input e_source_en_t source_selects
    );
    
    
    // stage 1, take the differences on the fabric
    // take different diff on fabric so vivado doesn't try to pull out the pre adder
    // (dsps cascading anyways so all 4 values should be pretty close so not worried
    // about this forcing them all together when they would otherwise be spaced out)
    logic signed [26:0] hy_diff, hx_diff, hyx_diff, hxy_diff; 
    logic signed [26:0] hx_t_s1, hx_b_s1, hy_l_s1, hy_r_s1;
    
    logic signed [26:0] ez_old_s1, psi_x_s1, psi_y_s1;
    logic signed [17:0] ca_s1, cb_s1, a_x_s1, b_x_s1, a_y_s1, b_y_s1;
    
    always_ff @(posedge clk) begin
        hxy_diff <= hx_b - hy_r;
        hyx_diff <= hy_l - hx_t;
        
        // hold other signals alongside
        ez_old_s1 <= ez_old; psi_x_s1 <= psi_x; psi_y_s1 <= psi_y;
        ca_s1 <= ca; cb_s1 <= cb; a_x_s1 <= a_x; b_x_s1 <= b_x; a_y_s1 <= a_y; b_y_s1 <= b_y;
        hx_t_s1 <= hx_t; hx_b_s1 <= hx_b; hy_l_s1 <= hy_l; hy_r_s1 <= hy_r;
    end
    
    
    
    // stage 2, multiply in the two dsps, register the output so that MREG = 1
    logic signed [45:0] psi_x_mult, psi_y_mult;
    
    logic signed [26:0] ez_old_s2, h_diff;
    logic signed [17:0] ca_s2, cb_s2, a_y_s2, a_x_s2;
    
    always_ff @(posedge clk) begin
        psi_x_mult <= b_x_s1 * psi_x_s1;
        psi_y_mult <= b_y_s1 * psi_y_s1;
        
        hy_diff <= hy_r_s1 - hy_l_s1;
        hx_diff <= hx_b_s1 - hx_t_s1;

        h_diff <= hxy_diff + hyx_diff;
        
        ez_old_s2 <= ez_old_s1; ca_s2 <= ca_s1; cb_s2 <= cb_s1; a_x_s2 <= a_x_s1; a_y_s2 <= a_y_s1;
    end
    
    
    
    // stage 3 added to give first dsp a register to place before the second dsp
    logic signed [45:0] psi_x_partial, psi_y_partial, hy_mult, hx_mult;
    logic signed [26:0] ez_old_s3, h_diff_s3;
    logic signed [17:0] ca_s3, cb_s3;
    always_ff @(posedge clk) begin
        psi_x_partial <= psi_x_mult + 46'sd65536;
        psi_y_partial <= psi_y_mult + 46'sd65536;
        
        hy_mult <= a_x_s2 * hy_diff;
        hx_mult <= a_y_s2 * hx_diff;
        
        ez_old_s3 <= ez_old_s2; ca_s3 <= ca_s2; cb_s3 <= cb_s2; h_diff_s3 <= h_diff;
    end
    
    
    
    // stage 4, do the cascaded add and the post adder rounding constant
    logic signed [45:0] psi_x_raw, psi_y_raw;
    
    logic signed [26:0] ez_old_s4, h_diff_s4;
    logic signed [17:0] ca_s4, cb_s4;
    
    always_ff @(posedge clk) begin
        psi_x_raw <= psi_x_partial + hy_mult;
        psi_y_raw <= psi_y_partial + hx_mult;
        
        ez_old_s4 <= ez_old_s3; ca_s4 <= ca_s3; cb_s4 <= cb_s3; h_diff_s4 <= h_diff_s3;
    end
    
    
    
    // stage 5, slice up the dsp outputs, completing rounding, then take the corrected difference
    // corrected difference moved to a new stage 5 (now 6) to fix timing.
    logic signed [26:0] psi_rounded_x, psi_rounded_y, corrected_diff;
    
    logic signed [26:0] ez_old_s5, h_diff_s5;
    logic signed [17:0] ca_s5, cb_s5;
    
    // 1 integer bit times 0 integer bits, so only 1 in the result (index 42), so just directly keep it
    // with the following 25 fractional bits, as opposed to further down with ez_out where index 42 is an
    // extra integer bit that we need to dump. the tie logic below in conjunction with the 46'sd65536 added
    // last cycle rounds normally, with ties broken to nearest even value.
    logic tie_x, tie_y;
    assign tie_x = (psi_x_raw[16:0] == 17'b0);
    assign tie_y = (psi_y_raw[16:0] == 17'b0);
    
    assign psi_rounded_x = {psi_x_raw[44], psi_x_raw[42:18], psi_x_raw[17] & ~tie_x};
    assign psi_rounded_y = {psi_y_raw[44], psi_y_raw[42:18], psi_y_raw[17] & ~tie_y};
    
    always_ff @(posedge clk) begin
        psi_x_out <= psi_rounded_x;
        psi_y_out <= psi_rounded_y;
        
        ez_old_s5 <= ez_old_s4; ca_s5 <= ca_s4; cb_s5 <= cb_s4; h_diff_s5 <= h_diff_s4;    
    end
    
    
    // stage 6, added later to improve timing, takes the corrected difference
    (* shreg_extract = "no" *) logic signed [26:0] ez_old_s6;
    (* shreg_extract = "no" *) logic signed [17:0] ca_s6, cb_s6;
    logic signed [26:0] half_diff_s6, psi_x_s6;
    
    always_ff @(posedge clk) begin
        half_diff_s6 <= h_diff_s5 + psi_y_out;
        
        ez_old_s6 <= ez_old_s5; ca_s6 <= ca_s5; cb_s6 <= cb_s5; psi_x_s6 <= psi_x_out;
    end
    
    
    // stage 7, added later to improve timing, does the second half of difference
    (* shreg_extract = "no" *) logic signed [26:0] ez_old_s7;
    (* shreg_extract = "no" *) logic signed [17:0] ca_s7, cb_s7;
    
    always_ff @(posedge clk) begin
        corrected_diff <= half_diff_s6 - psi_x_s6;
        
        ez_old_s7 <= ez_old_s6; ca_s7 <= ca_s6; cb_s7 <= cb_s6;
    end
    
    
    
    // stage 8, perform the multiplication in the dsps
    logic signed [45:0] e_mult, h_mult;
    
    always_ff @(posedge clk) begin
        e_mult <= ca_s7 * ez_old_s7;
        h_mult <= cb_s7 * corrected_diff;
    end
    
    
    
    // stage 9, post adding for rounding constant and cascade add the two multiplication results
    logic signed [45:0] ez_update_raw;
    
    always_ff @(posedge clk) begin
        ez_update_raw <= e_mult + h_mult + 46'sd32768;
    end
    
    
    
    // stage 10, slice up result for final output
    logic tie;
    assign tie = (ez_update_raw[15:0] == 16'b0);
    
    logic signed [26:0] ez_update;
    
    always_ff @(posedge clk) begin
        ez_update <= {ez_update_raw[44], ez_update_raw[41:17], ez_update_raw[16] & ~tie};
    end
    
    
    
    // SOURCE INJECTION STUFF HAPPENING IN PARALLEL:
    // (separate section so things don't get too mixed up, make sure stages stay aligned though).
    // 1 select stage + 2 addition stages gives 6 cycles of free time. Mainly need enough delay
    // in front to make it really easy for the selects and source data to arrive together, no
    // need for space between the two stages of adds because the selects need to arrive anyways,
    // better to just give a bunch of stages after the adds so it can be placed far away from
    // the above compute logic that needs to be clustered together.
    // giving everything 2 cycles to group (but gets more before entering this module as well),
    // then, then extra 4 cycles to travel to meet the update value
    // UPDATE: didn't see any timing issues in here from implementation even though they got absorbed
    // into SRLs, wasn't thinking about that before, but I'll put a couple shreg_extract attributes
    // here to avoid that just to make sure placement can find the best solutions.
    
    //stage 1, let the signals travel towards each other
    logic [3:0] source_selects_s1;
    logic signed [17:0] source_a_s1, source_b_s1, source_c_s1, source_d_s1;
    
    always_ff @(posedge clk) begin
        source_selects_s1 <= source_selects;
        source_a_s1 <= source_values.a; source_b_s1 <= source_values.b;
        source_c_s1 <= source_values.c; source_d_s1 <= source_values.d;
    end
    
    
    //stage 2, just let it go wherever
    logic [3:0] source_selects_s2;
    logic signed [17:0] source_a_s2, source_b_s2, source_c_s2, source_d_s2;
    always_ff @(posedge clk) begin
        source_selects_s2 <= source_selects_s1;
        source_a_s2 <= source_a_s1; source_b_s2 <= source_b_s1;
        source_c_s2 <= source_c_s1; source_d_s2 <= source_d_s1;
    end
    
    
    //stage 3, do the selects
    logic signed [17:0] source_ab_add, source_cd_add;
    logic signed [17:0] source_a_s3, source_b_s3, source_c_s3, source_d_s3;
    always_ff @(posedge clk) begin
        source_a_s3 <= source_selects_s2[3] ? source_a_s2 : 18'b0;
        source_b_s3 <= source_selects_s2[2] ? source_b_s2 : 18'b0;
        source_c_s3 <= source_selects_s2[1] ? source_c_s2 : 18'b0;
        source_d_s3 <= source_selects_s2[0] ? source_d_s2 : 18'b0;
    end
    
    
    //stage 4, do the first adds, extra bit to avoid overflow
    logic signed [18:0] source_ab_add_s4, source_cd_add_s4;
    always_ff @(posedge clk) begin
        source_ab_add <= source_a_s3 + source_b_s3;
        source_cd_add <= source_c_s3 + source_d_s3;
    end
    
    
    //stage 5, second add, another bit added
    (* shreg_extract = "no" *) logic signed [19:0] source_full_add;
    always_ff @(posedge clk) begin
        source_full_add <= source_ab_add + source_cd_add;
    end
    
    
    //stage 6
    logic signed [19:0] source_full_add_s6;
    always_ff @(posedge clk) begin
        source_full_add_s6 <= source_full_add;
    end
    
    
    //stage 7
    logic signed [19:0] source_full_add_s7;
    always_ff @(posedge clk) begin
        source_full_add_s7 <= source_full_add_s6;
    end
    
    
    //stage 8
    logic signed [19:0] source_full_add_s8;
    always_ff @(posedge clk) begin
        source_full_add_s8 <= source_full_add_s7;
    end
    
    //stage 9
    logic signed [19:0] source_full_add_s9;
    always_ff @(posedge clk) begin
        source_full_add_s9 <= source_full_add_s8;
    end
    
    
    //stage 10
    (* shreg_extract = "no" *) logic signed [19:0] source_full_add_s10;
    always_ff @(posedge clk) begin
        source_full_add_s10 <= source_full_add_s9;
    end
    
    
    //stage 11, do the final add for source(s) + field update with psi correction
    //to get the actual field value we want, finally do the sign extend now.
    logic signed [26:0] ez_out_s11;
    always_ff @(posedge clk) begin
        ez_out_s11 <= ez_update + $signed({{3{source_full_add_s10[19]}}, source_full_add_s10, 4'b0000});
    end
    
    
    //okay actually gonna add an 11th stage (now 12th), since I realize its immediately entering URAMs
    //on the next cycle and the URAMs have quite a bit of input delay, wasn't showing up on
    //my critical paths but I think it definitely forces this module to end next to the URAMs
    //which I probably want to avoid.
    always_ff @(posedge clk) begin
        ez_out <= ez_out_s11;
    end
    
    
endmodule
