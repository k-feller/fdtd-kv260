`timescale 1ns / 1ps


// This module instantiates the separate BRAM blocks used to hold the psi values, and holds the small arrays
// of a and b values in registers. As with field_store, data coming back from the calculation modules needs to
// be grouped up into the correct pairs for storing, but unlike field_store, this module also handles packaging
// the data leaving for the calculation modules into specific structures for calc_array to use, handling feeding
// in zeros when in the interior of the grid where PML is not applied (and there are no corresponding psi values
// in the BRAMs).
// boundary is a set of two flags sent from calc_control to decide when to apply PML corrections (send a=0 b=0
// for the corresponding directions when low), psi_rst is for when a new simulation is started, BRAM does not
// have a full reset on the memory, just on the output register, so this signal is applied for the entire first
// H and E passes to trigger this reset, instead of having to dedicate logic to writing zeros into the memory.
// The constants need to be written externally, but are never touched by anything else, the psi values are never
// written externally, since they always start at 0, they initialize to 0 (unlike URAM), and if a new simulation
// is started, then as mentioned above, psi_reset is used to treat the values as zero for the initial pass, then
// the values heldover from a previous simulation are overwritten and everything is back to normal. Neither
// constants nor psi need to be read externally, so there is no part of this module that needs to select between
// internal and external signals. (though this module also does not allow writes to the constant table when busy)
module pml_store import fdtd_pkg::*;
    (
    input clk,
    
    // timing of busy shouldn't be a concern here, it runs a bit long on either side but doesn't matter
    input busy,
    
    // LAT_URAM + LAT_STENCIL - LAT_BRAM
    input psi_addr_t rd_addr,
    
    // LAT_URAM + LAT_STENCIL - 1
    input pml_index_t pml_index,
    input boundary_t boundary,
    input logic psi_rst,
    
    // LAT_URAM + LAT_STENCIL
    output psi_in_t e_x, e_y, hx, hy,
    
    // LAT_PSI
    input psi_addr_t wr_addr,
    input psi_wr_en_t wr_en,
    input block_values_t psi_e_x_new, psi_e_y_new, psi_hx_new, psi_hy_new,
    
    
    // interface signals (just need write)
    input psi_coef_wr_t wr_package
    );
    
    // instantiate bram blocks for psi values
    genvar i;
    generate
        for(i = 0; i < 4; i++) begin
            // e_x
            bram_single bram_e_x_up
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.e_x),
                .wr_data({psi_e_x_new[i], psi_e_x_new[i+4]}),
                .wr_addr(wr_addr.x),
                .rd_addr(rd_addr.x),
                .rd_data({e_x[i].psi, e_x[i+4].psi})
            );
            
            bram_single bram_e_x_bot
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.e_x),
                .wr_data({psi_e_x_new[i+8], psi_e_x_new[i+12]}),
                .wr_addr(wr_addr.x),
                .rd_addr(rd_addr.x),
                .rd_data({e_x[i+8].psi, e_x[i+12].psi})
            );
            
            // e_y
            bram_single bram_e_y_up
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.e_y),
                .wr_data({psi_e_y_new[i], psi_e_y_new[i+4]}),
                .wr_addr(wr_addr.y),
                .rd_addr(rd_addr.y),
                .rd_data({e_y[i].psi, e_y[i+4].psi})
            );
            
            bram_single bram_e_y_bot
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.e_y),
                .wr_data({psi_e_y_new[i+8], psi_e_y_new[i+12]}),
                .wr_addr(wr_addr.y),
                .rd_addr(rd_addr.y),
                .rd_data({e_y[i+8].psi, e_y[i+12].psi})
            );
            
            // hx
            bram_single bram_hx_up
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.hx),
                .wr_data({psi_hx_new[i*2], psi_hx_new[(i*2)+1]}),
                .wr_addr(wr_addr.y),
                .rd_addr(rd_addr.y),
                .rd_data({hx[i*2].psi, hx[(i*2)+1].psi})
            );
            
            bram_single bram_hx_bot
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.hx),
                .wr_data({psi_hx_new[(i*2)+8], psi_hx_new[(i*2)+9]}),
                .wr_addr(wr_addr.y),
                .rd_addr(rd_addr.y),
                .rd_data({hx[(i*2)+8].psi, hx[(i*2)+9].psi})
            );
            
            // hy
            bram_single bram_hy_up
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.hy),
                .wr_data({psi_hy_new[i], psi_hy_new[i+4]}),
                .wr_addr(wr_addr.x),
                .rd_addr(rd_addr.x),
                .rd_data({hy[i].psi, hy[i+4].psi})
            );
            
            bram_single bram_hy_bot
            (
                .clk(clk),
                .rst(psi_rst),
                .wr_en(wr_en.hy),
                .wr_data({psi_hy_new[i+8], psi_hy_new[i+12]}),
                .wr_addr(wr_addr.x),
                .rd_addr(rd_addr.x),
                .rd_data({hy[i+8].psi, hy[i+12].psi})
            );
        end
    endgenerate
    
    
    
    // store a/b constants, need 256 constants stored, 32 a and 32 b for each field + direction pair
    // keep in mind the offset when creating the values to store, first value is intended to be 0,0,
    // and 33rd value is intended to be 0,0, since they are not intended to have PML corrections
    // 
    // rewrote this section to get it out of flip flops
    // registered write side (idle-only writes, so the extra stage is free)
    // and yes, I've realized that I used coeff and coef in different spots, I will try not to
    // do that again but it works right now so I don't want to replace all and randomly break something
    logic [3:0][3:0] coeff_wr_enables;
    logic [2:0] coeff_wr_addresses;
    coef_pair_t coeff_wr_data;

    always_ff @(posedge clk) begin
        coeff_wr_addresses <= wr_package.idx[2:0];
        coeff_wr_data <= wr_package.data;
        for (int a = 0; a < 4; a++)
            for (int l = 0; l < 4; l++)
                coeff_wr_enables[a][l] <= wr_package.wr_en && !busy
                            && wr_package.array_sel == 2'(a)
                            && wr_package.lane_sel  == 2'(l);
    end

    coef_pair_t coef_rd [0:3][0:3];

    generate
        for (genvar a = 0; a < 4; a++) begin : g_arr
            for (genvar l = 0; l < 4; l++) begin : g_lane
                logic [$bits(coef_pair_t)-1:0] rd_data_flat;

                pml_coeff_lutram u_pml_coeff_ram
                (
                    .clk(clk),
                    .wr_en(coeff_wr_enables[a][l]),
                    .wr_addr(coeff_wr_addresses),
                    .wr_data(coeff_wr_data),
                    .rd_addr((a == int'(COEF_EZ_X) || a == int'(COEF_HY))
                            ? pml_index.x[2:0] : pml_index.y[2:0]),
                    .rd_data(rd_data_flat)
                );

                assign coef_rd[a][l] = coef_pair_t'(rd_data_flat);
            end
        end
    endgenerate
    
    
    // Keep in mind that e_x is used for the left and right bounds, e_y for top and bottom,
    // which is the opposite of h_x and h_y which apply to the same coordinates as the fields
    // named, so the coordinates aren't referring to the same thing.
    always_ff @(posedge clk) begin
        for (int i = 0; i < 4; i++) begin
            if(boundary.x) begin
                {e_x[i].a, e_x[i].b} <= coef_rd[COEF_EZ_X][i];
                {e_x[i+4].a, e_x[i+4].b} <= coef_rd[COEF_EZ_X][i];
                {e_x[i+8].a, e_x[i+8].b} <= coef_rd[COEF_EZ_X][i];
                {e_x[i+12].a, e_x[i+12].b} <= coef_rd[COEF_EZ_X][i];
                
                {hy[i].a, hy[i].b} <= coef_rd[COEF_HY][i];
                {hy[i+4].a, hy[i+4].b} <= coef_rd[COEF_HY][i];
                {hy[i+8].a, hy[i+8].b} <= coef_rd[COEF_HY][i];
                {hy[i+12].a, hy[i+12].b} <= coef_rd[COEF_HY][i];
            end
            else begin
                {e_x[i].a, e_x[i].b} <= 0;
                {e_x[i+4].a, e_x[i+4].b} <= 0;
                {e_x[i+8].a, e_x[i+8].b} <= 0;
                {e_x[i+12].a, e_x[i+12].b} <= 0;
                
                {hy[i].a, hy[i].b} <= 0;
                {hy[i+4].a, hy[i+4].b} <= 0;
                {hy[i+8].a, hy[i+8].b} <= 0;
                {hy[i+12].a, hy[i+12].b} <= 0;
            end
            
            if(boundary.y) begin
                {e_y[4*i].a, e_y[4*i].b} <= coef_rd[COEF_EZ_Y][i];
                {e_y[4*i+1].a, e_y[4*i+1].b} <= coef_rd[COEF_EZ_Y][i];
                {e_y[4*i+2].a, e_y[4*i+2].b} <= coef_rd[COEF_EZ_Y][i];
                {e_y[4*i+3].a, e_y[4*i+3].b} <= coef_rd[COEF_EZ_Y][i];
                
                {hx[4*i].a, hx[4*i].b} <= coef_rd[COEF_HX][i];
                {hx[4*i+1].a, hx[4*i+1].b} <= coef_rd[COEF_HX][i];
                {hx[4*i+2].a, hx[4*i+2].b} <= coef_rd[COEF_HX][i];
                {hx[4*i+3].a, hx[4*i+3].b} <= coef_rd[COEF_HX][i];
            end
            else begin
                {e_y[4*i].a, e_y[4*i].b} <= 0;
                {e_y[4*i+1].a, e_y[4*i+1].b} <= 0;
                {e_y[4*i+2].a, e_y[4*i+2].b} <= 0;
                {e_y[4*i+3].a, e_y[4*i+3].b} <= 0;
                
                {hx[4*i].a, hx[4*i].b} <= 0;
                {hx[4*i+1].a, hx[4*i+1].b} <= 0;
                {hx[4*i+2].a, hx[4*i+2].b} <= 0;
                {hx[4*i+3].a, hx[4*i+3].b} <= 0;
            end
        end
    end
    
endmodule
