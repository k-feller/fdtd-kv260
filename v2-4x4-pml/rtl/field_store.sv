`timescale 1ns / 1ps


// This module stores 1 constant value and 2 field values in each of 24 URAMs,
// then the other sets of 3 constants corresponding with the pair of field values
// into 18 URAMs (as opposed to 24 when storing all 4 corresponding constants before)
// The external side still has full priority over the 18 constant URAM writes, but it
// will now need to write in the constants for the field URAMs as well.
// The Ca/Da value corresponding to the upper/left of the field pair will be the one
// stored inside of the field URAM, in the 18 MSBs, next 54 bits are upper/left then
// bottom/right.
// For reference for writing to constant URAMs from PS side, first 6
// (MSBs for constant write enables) are E, ordered in row major as usual
// ([Cb_0.1, Ca_0.2, Cb_0.2, Cb_1.1], [Ca_1.2, Cb_1.2, Cb_2.1, Ca_2.2], [Cb_2.2...),
// then Hy, then Hx.
// Make sure testbench checks that extra constant stays the same, off by a cycle on the
// shift register would be really bad.
module field_store import fdtd_pkg::*;
    (
    input clk,
    
    // arrives first ("0" latency)
    input rd_addr_field_t rd_addr,
    input logic reading, // holds through LAT_TOTAL
    input logic [11:0] source_addr,
    input logic [3:0] source_recur,
    input logic source_done,
    
    // LAT_URAM
    output field_data_t field_data,
    output const_data_t const_data,
    
    //LAT_URAM + LAT_STENCIL = LAT_URAM + LAT_SOURCE (currently)
    output e_sources_t source_values,
    output source_selects_t source_selects,
    
    // LAT_TOTAL
    input field_write_t write_signals,
    input block_values_t ez_new, hx_new, hy_new,
    input logic writing,
    
    
    // interface signals
    input host_wr_t write_package,
    input host_rd_t read_package,
    output logic [53:0] ext_rd_data // only need to read fields
    );
    
    
    // resolve conflicting signals between outside interface and calc controls
    logic [11:0] base_addr, up_row_hx_addr, left_col_hy_addr, write_addr;
    logic [43:0] concatenated_enables; // helps me easily assign the enables
    logic [7:0] wr_en_ez, wr_en_hx, wr_en_hy;
    logic [5:0] wr_en_c_ez, wr_en_d_hy, wr_en_d_hx;
    logic wr_en_source_mask, wr_en_source_values;
    
    assign {wr_en_source_mask, wr_en_source_values, wr_en_c_ez, wr_en_d_hy, wr_en_d_hx,
                    wr_en_ez, wr_en_hy, wr_en_hx} = concatenated_enables;
    
    //keeping this around for now for reference/just in case
    /*always_comb begin
        if(busy) begin
            base_addr = rd_addr.base;
            up_row_hx_addr = rd_addr.hx0;
            left_col_hy_addr = rd_addr.hy0;
            concatenated_enables = {18'b0, {8{write_signals.e_en}}, {16{write_signals.h_en}}};
            write_addr = write_signals.wr_addr;
        end
        else begin
            base_addr = read_package.rd_addr;
            up_row_hx_addr = read_package.rd_addr;
            left_col_hy_addr = read_package.rd_addr;
            concatenated_enables = write_package.wr_en ? (42'd1 << write_package.wr_sel) : 42'd0;
            write_addr = write_package.wr_addr;
        end
    end*/
    
    // rewrote muxes to use reading/writing instead of busy, also no need to select reads for the
    // constant URAMs, never going to externally read them.    
    always_comb begin
        if(reading) begin
            base_addr = rd_addr.base;
            up_row_hx_addr = rd_addr.hx0;
            left_col_hy_addr = rd_addr.hy0;
        end
        else begin
            base_addr = read_package.rd_addr;
            up_row_hx_addr = read_package.rd_addr;
            left_col_hy_addr = read_package.rd_addr;
        end
        
        if(writing) begin
            concatenated_enables = {20'b0, {8{write_signals.e_en}}, {16{write_signals.h_en}}};
            write_addr = write_signals.wr_addr;
        end
        else begin
            concatenated_enables = write_package.wr_en ? (44'd1 << write_package.wr_sel) : 44'd0;
            write_addr = write_package.wr_addr;
        end
    end
    
    
    
    // handle external read selection, to be conistent with the write ordering: Ez, Hy, Hx
    // so 23 is ez[7], 0 is Hx[0].
    logic [RD_SEL_W-1:0] rd_sel_reg [0:LAT_URAM];
    logic [RD_SEL_W-1:0] rd_sel_delayed;
    assign rd_sel_delayed = rd_sel_reg[LAT_URAM];
    
    // dont touch because these were getting merged with the stencil_window registers feeding
    // the calculation modules
    (* dont_touch = "true" *) logic [53:0] ez_rd_out [7:0], hy_rd_out[7:0], hx_rd_out[7:0];
    always_ff @(posedge clk) begin
        for(int i = 0; i < 8; i++) begin
            ez_rd_out[7-i] <= {field_data.ez[7 - i].first, field_data.ez[7 - i].second};
            hy_rd_out[7-i] <= {field_data.hy[7 - i].first, field_data.hy[7 - i].second};
            hx_rd_out[7-i] <= {field_data.hx[7 - i].first, field_data.hx[7 - i].second};
        end
    end
    
    logic [53:0] ez_rd_muxed, hy_rd_muxed, hx_rd_muxed;
    //split the mux this time
    logic [1:0] rd_sel_delayed_msbs;
    logic [2:0] rd_sel_delayed_lsbs;
    assign rd_sel_delayed_lsbs = rd_sel_delayed[2:0];
    always_ff @(posedge clk) begin
        rd_sel_reg[0] <= read_package.rd_sel;
        for(int i = 0; i < LAT_URAM; i++) rd_sel_reg[i+1] <= rd_sel_reg[i];
        
        ez_rd_muxed <= ez_rd_out[rd_sel_delayed_lsbs];
        hy_rd_muxed <= hy_rd_out[rd_sel_delayed_lsbs];
        hx_rd_muxed <= hx_rd_out[rd_sel_delayed_lsbs];
        
        rd_sel_delayed_msbs <= rd_sel_delayed[4:3];
    end
    
    //add a third stage for the final mux
    always_ff @(posedge clk) begin
        case(rd_sel_delayed_msbs)
            2'b00: ext_rd_data <= hx_rd_muxed;
            2'b01: ext_rd_data <= hy_rd_muxed;
            2'b10: ext_rd_data <= ez_rd_muxed;
            default ext_rd_data <= 54'b0;
        endcase
    end
    
    
    //signals for holding extra coefficient
    coef_t coef_ez_out [7:0], coef_hx_out [7:0], coef_hy_out [7:0],
            coef_ez_in [7:0], coef_hx_in [7:0], coef_hy_in [7:0];
    
    // instantiate field URAMs
    genvar i;
    generate
        for(i = 0; i < 4; i++) begin : gen_ez
            uram_single #(.WIDTH(72)) ez_uram_up
            (
                .clk(clk),
                .w_en(wr_en_ez[i]),
                .wr_data(writing ? {coef_ez_in[i], ez_new[i], ez_new[i+4]} : write_package.wr_data),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({coef_ez_out[i], field_data.ez[i].first, field_data.ez[i].second})
            );
            
            uram_single #(.WIDTH(72)) ez_uram_bot
            (
                .clk(clk),
                .w_en(wr_en_ez[i+4]),
                .wr_data(writing ? {coef_ez_in[i+4], ez_new[i+8], ez_new[i+12]} : write_package.wr_data),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({coef_ez_out[i+4], field_data.ez[i+4].first, field_data.ez[i+4].second})
            );
            
            const_shift_register ez_extra_const_reg_up
            (
                .clk(clk),
                .coef_in(coef_ez_out[i]),
                .coef_out(coef_ez_in[i])
            );
            
            const_shift_register ez_extra_const_reg_bot
            (
                .clk(clk),
                .coef_in(coef_ez_out[i+4]),
                .coef_out(coef_ez_in[i+4])
            );
            
        end
        
        // non "left" (index 0, 4, 8...) hy
        for(i = 1; i < 4; i++) begin : gen_hy
            uram_single #(.WIDTH(72)) hy_uram_up
            (
                .clk(clk),
                .w_en(wr_en_hy[i]),
                .wr_data(writing ? {coef_hy_in[i], hy_new[i], hy_new[i+4]} : write_package.wr_data),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({coef_hy_out[i], field_data.hy[i].first, field_data.hy[i].second})
            );
            
            uram_single #(.WIDTH(72)) hy_uram_bot
            (
                .clk(clk),
                .w_en(wr_en_hy[i+4]),
                .wr_data(writing ? {coef_hy_in[i+4], hy_new[i+8], hy_new[i+12]} : write_package.wr_data),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({coef_hy_out[i+4], field_data.hy[i+4].first, field_data.hy[i+4].second})
            );
            
            const_shift_register hy_extra_const_reg_up
            (
                .clk(clk),
                .coef_in(coef_hy_out[i]),
                .coef_out(coef_hy_in[i])
            );
            
            const_shift_register hy_extra_const_reg_bot
            (
                .clk(clk),
                .coef_in(coef_hy_out[i+4]),
                .coef_out(coef_hy_in[i+4])
            );
        end
        
        // left edge 
        uram_single #(.WIDTH(72)) hy_uram_up_l
        (
            .clk(clk),
            .w_en(wr_en_hy[0]),
            .wr_data(writing ? {coef_hy_in[0], hy_new[0], hy_new[4]} : write_package.wr_data),
            .wr_addr(write_addr),
            .rd_addr(left_col_hy_addr),
            .rd_data({coef_hy_out[0], field_data.hy[0].first, field_data.hy[0].second})
        );
        
        uram_single #(.WIDTH(72)) hy_uram_bot_l
        (
            .clk(clk),
            .w_en(wr_en_hy[4]),
            .wr_data(writing ? {coef_hy_in[4], hy_new[8], hy_new[12]} : write_package.wr_data),
            .wr_addr(write_addr),
            .rd_addr(left_col_hy_addr),
            .rd_data({coef_hy_out[4], field_data.hy[4].first, field_data.hy[4].second})
        );
        
        const_shift_register hy_extra_const_reg_up_l
        (
            .clk(clk),
            .coef_in(coef_hy_out[0]),
            .coef_out(coef_hy_in[0])
        );
            
        const_shift_register hy_extra_const_reg_bot_l
        (
            .clk(clk),
            .coef_in(coef_hy_out[4]),
            .coef_out(coef_hy_in[4])
        );
        
        
        
        // non "upper" Hx URAMs
        for(i = 2; i < 8; i++) begin : gen_hx
            uram_single #(.WIDTH(72)) hx_uram
            (
                .clk(clk),
                .w_en(wr_en_hx[i]),
                .wr_data(writing ? {coef_hx_in[i], hx_new[i*2], hx_new[(i*2)+1]} : write_package.wr_data),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({coef_hx_out[i], field_data.hx[i].first, field_data.hx[i].second})
            );
            
            const_shift_register hx_extra_const_reg
            (
                .clk(clk),
                .coef_in(coef_hx_out[i]),
                .coef_out(coef_hx_in[i])
            );
        end
        
        // "upper" Hx
        uram_single #(.WIDTH(72)) hx_uram_up_l
        (
            .clk(clk),
            .w_en(wr_en_hx[0]),
            .wr_data(writing ? {coef_hx_in[0], hx_new[0], hx_new[1]} : write_package.wr_data),
            .wr_addr(write_addr),
            .rd_addr(up_row_hx_addr),
            .rd_data({coef_hx_out[0], field_data.hx[0].first, field_data.hx[0].second})
        );
        
        uram_single #(.WIDTH(72)) hx_uram_up_r
        (
            .clk(clk),
            .w_en(wr_en_hx[1]),
            .wr_data(writing ? {coef_hx_in[1], hx_new[2], hx_new[3]} : write_package.wr_data),
            .wr_addr(write_addr),
            .rd_addr(up_row_hx_addr),
            .rd_data({coef_hx_out[1], field_data.hx[1].first, field_data.hx[1].second})
        );
        
        const_shift_register hx_extra_const_reg_up_l
        (
            .clk(clk),
            .coef_in(coef_hx_out[0]),
            .coef_out(coef_hx_in[0])
        );
            
        const_shift_register hx_extra_const_reg_up_r
        (
            .clk(clk),
            .coef_in(coef_hx_out[1]),
            .coef_out(coef_hx_in[1])
        );
        
    endgenerate
    
    
    //have to be careful with struct bit order
    logic [431:0] last_three_coef_ez, last_three_coef_hy, last_three_coef_hx;
    
    
    generate
        for(i = 0; i < 8; i++) begin
            //make sure the struct order doesn't get messed with later
            assign const_data.ez[i] = {coef_ez_out[i], last_three_coef_ez[431-(i*54):378-(i*54)]};
            assign const_data.hy[i] = {coef_hy_out[i], last_three_coef_hy[431-(i*54):378-(i*54)]};
            assign const_data.hx[i] = {coef_hx_out[i], last_three_coef_hx[431-(i*54):378-(i*54)]};
        end
        
        for(i = 0; i < 6; i++) begin : gen_const
            uram_single #(.WIDTH(72)) e_const_uram
            (
                .clk(clk),
                .w_en(wr_en_c_ez[i]),
                .wr_data(write_package.wr_data),
                .wr_addr(write_package.wr_addr),
                .rd_addr(rd_addr.base),
                .rd_data(last_three_coef_ez[431-(i*72):360-(i*72)])
            );
            
            uram_single #(.WIDTH(72)) hy_const_uram
            (
                .clk(clk),
                .w_en(wr_en_d_hy[i]),
                .wr_data(write_package.wr_data),
                .wr_addr(write_package.wr_addr),
                .rd_addr(rd_addr.base),
                .rd_data(last_three_coef_hy[431-(i*72):360-(i*72)])
            );
            
            uram_single #(.WIDTH(72)) hx_const_uram
            (
                .clk(clk),
                .w_en(wr_en_d_hx[i]),
                .wr_data(write_package.wr_data),
                .wr_addr(write_package.wr_addr),
                .rd_addr(rd_addr.base),
                .rd_data(last_three_coef_hx[431-(i*72):360-(i*72)])
            );
        end        
    endgenerate
    
    // logic for the source injection BRAMs, they have 3 cycles of latency to match the URAMs here,
    // however they don't need to pass through stencil_window, so need to hold 2 stages here, use that
    // to select whether to repeat every 4096 stages or not.
    // only need to read during calc cycle, only need to write externally, so no conflict there.
    
    logic [11:0] rd_addr_r, rd_addr_rr; //used for 4 bit select
    always_ff @(posedge clk) begin
        rd_addr_r <= rd_addr.base;
        rd_addr_rr <= rd_addr_r;
    end
    
    logic [11:0] source_addr_r;
    logic source_done_r;
    logic [11:0] source_addresses [3:0];
    always_ff @(posedge clk) begin
        source_addr_r <= source_addr;
        source_done_r <= source_done;
        for(int x = 0; x < 4; x++) begin
            if(source_recur[x] != 1 && source_done_r) source_addresses[x] <= 4095;
            else source_addresses[x] <= source_addr_r;
        end
    end
    
    generate
        // each set of source data
        for(i = 0; i < 4; i++) begin
            source_bram u_source_bram
            (
                .clk(clk),
                .wr_en(wr_en_source_values),
                .rd_addr(source_addresses[i]), 
                .wr_addr(write_package.wr_addr),
                .wr_data(write_package.wr_data[71-(i*18):54-(i*18)]),
                .rd_data(source_values[71-(i*18):54-(i*18)])
            );
        end
        
        for(i = 0; i < 16; i++) begin
            source_mask_bram u_source_mask_bram
            (
                .clk(clk),
                .wr_en(wr_en_source_mask),
                .rd_addr(rd_addr_rr), 
                .wr_addr(write_package.wr_addr),
                .wr_data(write_package.wr_data[63-(i*4):60-(i*4)]),
                .rd_data(source_selects[i])
            );
        end
        
    endgenerate
    
    
endmodule
