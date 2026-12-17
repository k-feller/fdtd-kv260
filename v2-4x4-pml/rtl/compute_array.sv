`timescale 1ns / 1ps


// This module instantiates each of the 16 e_cell_compute and 32 h_cell_compute instances,
// all the values passed into and out of this module are deliberately arranged in ways to make
// it straightforward, all of the wrangling of the data into the structs passed into this module
// is done in stencil_window and pml_store, and all of the fitting it back together into the
// correct format for the memory is also done in the field_store and pml_store modules.
module compute_array import fdtd_pkg::*;
    (
    input logic clk,
    
    // in at LAT_URAM + LAT_STENCIL:
    // from stencil_window:
    input ez_calc_in_t ez_in,
    input hx_calc_in_t hx_in,
    input hy_calc_in_t hy_in,
    // from pml_store:
    input psi_in_t psi_e_x, psi_e_y, psi_hx, psi_hy,
    // from field_store:
    input e_sources_t source_values,
    input source_selects_t source_selects,

    // out at LAT_TOTAL:
    // to field_store:
    output block_values_t ez_new, hx_new, hy_new,

    // out at LAT_PSI:
    // to pml_store:
    output block_values_t psi_e_x_new, psi_e_y_new, psi_hx_new, psi_hy_new
    );
    
    genvar i;
    generate    
        for (i = 0; i < CELLS_PER_BLOCK; i++) begin : g_cell

            e_cell_compute u_ez (
                .clk(clk),
                .hx_t(ez_in[i].hx_up),
                .hx_b(ez_in[i].hx_bot),
                .hy_l(ez_in[i].hy_left),
                .hy_r(ez_in[i].hy_right),
                .ez_old(ez_in[i].ez),
                .psi_x(psi_e_x[i].psi),
                .psi_y(psi_e_y[i].psi),
                .ca(ez_in[i].ca),
                .cb(ez_in[i].cb),
                .a_x(psi_e_x[i].a),
                .b_x(psi_e_x[i].b),
                .a_y(psi_e_y[i].a),
                .b_y(psi_e_y[i].b),
                .ez_out(ez_new[i]),
                .psi_x_out(psi_e_x_new[i]),
                .psi_y_out(psi_e_y_new[i]),
                .source_values(source_values),
                .source_selects(source_selects[i])
            );

            h_cell_compute u_hx (
                .clk(clk),
                .e_1(hx_in[i].ez_up),
                .e_2(hx_in[i].ez_bot),
                .psi(psi_hx[i].psi),
                .h_old(hx_in[i].hx),
                .da(hx_in[i].da),
                .db(hx_in[i].db),
                .a(psi_hx[i].a),
                .b(psi_hx[i].b),
                .h_out(hx_new[i]),
                .psi_out(psi_hx_new[i])
            );

            h_cell_compute u_hy (
                .clk(clk),
                .e_1(hy_in[i].ez_right),
                .e_2(hy_in[i].ez_left),
                .psi(psi_hy[i].psi),
                .h_old(hy_in[i].hy),
                .da(hy_in[i].da),
                .db(hy_in[i].db),
                .a(psi_hy[i].a),
                .b(psi_hy[i].b),
                .h_out(hy_new[i]),
                .psi_out(psi_hy_new[i])
            );
        end
    endgenerate

endmodule
