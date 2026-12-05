`timescale 1ns / 1ps


// This module instantiates the separate URAM blocks used to hold field and field constant (Ca,Cb,Da,Db) values,
// as well as handles the grouping of data coming back from the calculation modules into the correct format.
// It also directly communicates with the external communication wrapper, using the busy signal from calc_control
// to decide which source to hand control off to. The constants never need to be written to by the calculation side,
// and they never need to be read by the PS side, so there is no conflict there, though it does still prevent
// writing constants when busy. The fields, however, need to be both read from and written to by both.
module field_store import fdtd_pkg::*;
    (
    input clk,
    
    // arrives first ("0" latency)
    input rd_addr_field_t rd_addr,
    input busy, // holds through LAT_TOTAL
    
    // LAT_URAM
    output field_data_t field_data,
    output const_data_t const_data,
    
    // LAT_TOTAL
    input field_write_t write_signals,
    input block_values_t ez_new, hx_new, hy_new,
    
    
    // interface signals
    input host_wr_t write_package,
    input host_rd_t read_package,
    output [53:0] ext_rd_data // only need to read fields
    );
    
    
    // resolve conflicting signals between outside interface and calc controls
    logic [11:0] base_addr, up_row_hx_addr, left_col_hy_addr, write_addr;
    logic [47:0] concatenated_enables; // helps me easily assign the enables
    logic [7:0] wr_en_ez, wr_en_hx, wr_en_hy, wr_en_c_ez, wr_en_d_hx, wr_en_d_hy;
    block_values_t ez_wr_data, hx_wr_data, hy_wr_data;
    
    assign {wr_en_d_hy, wr_en_d_hx, wr_en_c_ez, wr_en_hy, wr_en_hx, wr_en_ez} = concatenated_enables;
    
    always_comb begin
        if(busy) begin
            base_addr = rd_addr.base;
            up_row_hx_addr = rd_addr.hx0;
            left_col_hy_addr = rd_addr.hy0;
            concatenated_enables = {24'b0, {16{write_signals.h_en}}, {8{write_signals.e_en}}};
            write_addr = write_signals.wr_addr;
            ez_wr_data = ez_new; hx_wr_data = hx_new; hy_wr_data = hy_new;
        end
        else begin
            base_addr = read_package.rd_addr;
            up_row_hx_addr = read_package.rd_addr;
            left_col_hy_addr = read_package.rd_addr;
            concatenated_enables = write_package.wr_en ? (48'd1 << write_package.wr_sel) : 48'd0;
            write_addr = write_package.wr_addr;
            {ez_wr_data, hx_wr_data, hy_wr_data} = {24{{write_package.wr_data[53:0]}}};
        end
    end
    
    
    // instantiate field URAMs
    genvar i;
    generate
        for(i = 0; i < 4; i++) begin
            uram_single #(.WIDTH(54)) ez_uram_up
            (
                .clk(clk),
                .w_en(wr_en_ez[i]),
                .wr_data({ez_wr_data[i], ez_wr_data[i+4]}),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({field_data.ez[i].first, field_data.ez[i].second})
            );
            
            uram_single #(.WIDTH(54)) ez_uram_bot
            (
                .clk(clk),
                .w_en(wr_en_ez[i+4]),
                .wr_data({ez_wr_data[i+8], ez_wr_data[i+12]}),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({field_data.ez[i+4].first, field_data.ez[i+4].second})
            );
        end
        
        // non "left" (index 0, 4, 8...) hy
        for(i = 1; i < 4; i++) begin
            uram_single #(.WIDTH(54)) hy_uram_up
            (
                .clk(clk),
                .w_en(wr_en_hy[i]),
                .wr_data({hy_wr_data[i], hy_wr_data[i+4]}),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({field_data.hy[i].first, field_data.hy[i].second})
            );
            
            uram_single #(.WIDTH(54)) hy_uram_bot
            (
                .clk(clk),
                .w_en(wr_en_hy[i+4]),
                .wr_data({hy_wr_data[i+8], hy_wr_data[i+12]}),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({field_data.hy[i+4].first, field_data.hy[i+4].second})
            );
        end
        
        // left edge 
        uram_single #(.WIDTH(54)) hy_uram_up_l
        (
            .clk(clk),
            .w_en(wr_en_hy[0]),
            .wr_data({hy_wr_data[0], hy_wr_data[4]}),
            .wr_addr(write_addr),
            .rd_addr(left_col_hy_addr),
            .rd_data({field_data.hy[0].first, field_data.hy[0].second})
        );
        
        uram_single #(.WIDTH(54)) hy_uram_bot_l
        (
            .clk(clk),
            .w_en(wr_en_hy[4]),
            .wr_data({hy_wr_data[8], hy_wr_data[12]}),
            .wr_addr(write_addr),
            .rd_addr(left_col_hy_addr),
            .rd_data({field_data.hy[4].first, field_data.hy[4].second})
        );
        
        
        
        // non "upper" Hx URAMs
        for(i = 2; i < 8; i++) begin
            uram_single #(.WIDTH(54)) hx_uram
            (
                .clk(clk),
                .w_en(wr_en_hx[i]),
                .wr_data({hx_wr_data[i*2], hx_wr_data[(i*2)+1]}),
                .wr_addr(write_addr),
                .rd_addr(base_addr),
                .rd_data({field_data.hx[i].first, field_data.hx[i].second})
            );
        end
        
        // "upper" Hx
        uram_single #(.WIDTH(54)) hx_uram_up_l
        (
            .clk(clk),
            .w_en(wr_en_hx[0]),
            .wr_data({hx_wr_data[0], hx_wr_data[1]}),
            .wr_addr(write_addr),
            .rd_addr(up_row_hx_addr),
            .rd_data({field_data.hx[0].first, field_data.hx[0].second})
        );
        
        uram_single #(.WIDTH(54)) hx_uram_up_r
        (
            .clk(clk),
            .w_en(wr_en_hx[1]),
            .wr_data({hx_wr_data[2], hx_wr_data[3]}),
            .wr_addr(write_addr),
            .rd_addr(up_row_hx_addr),
            .rd_data({field_data.hx[1].first, field_data.hx[1].second})
        );
        
    endgenerate
    
    // constant URAMs, should be a bit more straightforward
    generate
        for(i = 0; i < 8; i++) begin
            uram_single #(.WIDTH(72)) e_const_uram_up
            (
                .clk(clk),
                .w_en(wr_en_c_ez[i]),
                .wr_data(write_package.wr_data),
                .wr_addr(write_package.wr_addr),
                .rd_addr(base_addr),
                .rd_data(const_data.ez[i])
            );
            
            uram_single #(.WIDTH(72)) hy_const_uram_up
            (
                .clk(clk),
                .w_en(wr_en_d_hy[i]),
                .wr_data(write_package.wr_data),
                .wr_addr(write_package.wr_addr),
                .rd_addr(base_addr),
                .rd_data(const_data.hy[i])
            );
            
            uram_single #(.WIDTH(72)) hx_const_uram
            (
                .clk(clk),
                .w_en(wr_en_d_hx[i]),
                .wr_data(write_package.wr_data),
                .wr_addr(write_package.wr_addr),
                .rd_addr(base_addr),
                .rd_data(const_data.hx[i])
            );
        end        
    endgenerate
    
endmodule
