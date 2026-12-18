`timescale 1ns / 1ps


// This module should just be used to instantiate and hook up the various modules used for the calculations
// Planning on having the logic to handle the communication data formatting above this.
module fdtd_core import fdtd_pkg::*;
    (
    input logic clk,

    // for the AXI wrapper
    input start_t start_package, // start signals
    input host_wr_t write_package, // field and associated constants writes
    input host_rd_t read_package, // field URAM read request
    output field_pair_t ext_rd_data, // field URAM data sent out to PS
    input psi_coef_wr_t psi_const_write, // psi a/b coefficient writes
    output logic busy // tells the PS not to try anything
    );
    
    // register AXI rd/wr inputs, might remove depending on how I implement the upstream
    // stuff, but for testing timing of the level beneath I will assume there is
    // a 1 ns delay coming from above. might need to register the output of
    // the big muxes eventually, but currently the 1 ns input delay is causing
    // -0.352ns so it should be fine
    // okay screwed up the timing even more, a bunch of congestion, I'm gonna
    // add a bunch of stages to let these guys sit as far as they want away.
    localparam EXT_DELAY = 2;
    
    start_t start_package_r[0:EXT_DELAY-1];
    field_pair_t ext_rd_data_r[0:EXT_DELAY-1];
    host_wr_t write_package_r[0:EXT_DELAY-1];
    host_rd_t read_package_r[0:EXT_DELAY-1];
    psi_coef_wr_t psi_const_write_r[0:EXT_DELAY-1];
    
    always_ff @(posedge clk) begin
        ext_rd_data <= ext_rd_data_r[0];
        write_package_r[0] <= write_package;
        read_package_r[0] <= read_package;
        psi_const_write_r[0] <= psi_const_write;
        start_package_r[0] <= start_package;
        for(int i = 0; i < EXT_DELAY-1; i++) begin
            write_package_r[i+1] <= write_package_r[i];
            read_package_r[i+1] <= read_package_r[i];
            psi_const_write_r[i+1] <= psi_const_write_r[i];
            start_package_r[i+1] <= start_package_r[i];
            ext_rd_data_r[i] <= ext_rd_data_r[i+1];
        end
    end
    
    

    // calc_control outputs
    rd_addr_field_t rd_addr_field;
    psi_addr_t rd_addr_psi, wr_addr_psi;
    ez_edge_t ez_edge;
    pml_index_t pml_index;
    boundary_t boundary;
    logic psi_rst;
    psi_wr_en_t wr_en_psi;
    field_write_t field_write_signals;
    logic reading, writing;
    logic [11:0] source_addr;
    logic [3:0] source_recur;
    logic source_done;

    // field_store to stencil_window
    field_data_t field_data;
    const_data_t const_data;

    // stencil_window to compute_array
    ez_calc_in_t ez_stencil;
    hx_calc_in_t hx_stencil;
    hy_calc_in_t hy_stencil;

    // pml_store to compute_array
    psi_in_t psi_e_x, psi_e_y, psi_hx, psi_hy;

    // compute_array to field_store
    block_values_t ez_new, hx_new, hy_new;

    // compute_array to pml_store
    block_values_t psi_e_x_new, psi_e_y_new, psi_hx_new, psi_hy_new;
    
    // field_store to compute_array
    e_sources_t source_values;
    source_selects_t source_selects;


    calc_control u_calc_control
    (
        .clk(clk),
        .start_package(start_package_r[EXT_DELAY-1]),
        .busy(busy),
        .rd_addr_field(rd_addr_field),
        .reading(reading),
        .source_addr(source_addr),
        .source_recur(source_recur),
        .source_done(source_done),
        .rd_addr_psi(rd_addr_psi),
        .ez_edge(ez_edge),
        .pml_index(pml_index),
        .boundary(boundary),
        .psi_rst(psi_rst),
        .wr_addr_psi(wr_addr_psi),
        .wr_en_psi(wr_en_psi),
        .field_write_signals(field_write_signals),
        .writing(writing)
    );

    field_store u_field_store
    (
        .clk(clk),
        .rd_addr(rd_addr_field),
        .reading(reading),
        .source_addr(source_addr),
        .source_recur(source_recur),
        .source_done(source_done),
        .field_data(field_data),
        .const_data(const_data),
        .source_values(source_values),
        .source_selects(source_selects),
        .write_signals(field_write_signals),
        .ez_new(ez_new),
        .hx_new(hx_new),
        .hy_new(hy_new),
        .writing(writing),
        .write_package(write_package_r[EXT_DELAY-1]),
        .read_package(read_package_r[EXT_DELAY-1]),
        .ext_rd_data(ext_rd_data_r[EXT_DELAY-1])
    );
    
    //add another set of registers for stencil_window outputs so not everything
    //gets absorbed into DSPs
    (* shreg_extract = "no" *) ez_calc_in_t ez_stencil_r;
    (* shreg_extract = "no" *) hy_calc_in_t hy_stencil_r;
    (* shreg_extract = "no" *) hx_calc_in_t hx_stencil_r;
    always_ff @(posedge clk) begin
        ez_stencil_r <= ez_stencil;
        hy_stencil_r <= hy_stencil;
        hx_stencil_r <= hx_stencil;
    end

    stencil_window u_stencil_window
    (
        .clk(clk),
        .field_data(field_data),
        .const_data(const_data),
        .ez_edge(ez_edge),
        .ez_stencil(ez_stencil),
        .hx_stencil(hx_stencil),
        .hy_stencil(hy_stencil)
    );

    pml_store u_pml_store
    (
        .clk(clk),
        .busy(busy),
        .rd_addr(rd_addr_psi),
        .pml_index(pml_index),
        .boundary(boundary),
        .psi_rst(psi_rst),
        .e_x(psi_e_x),
        .e_y(psi_e_y),
        .hx(psi_hx),
        .hy(psi_hy),
        .wr_addr(wr_addr_psi),
        .wr_en(wr_en_psi),
        .psi_e_x_new(psi_e_x_new),
        .psi_e_y_new(psi_e_y_new),
        .psi_hx_new(psi_hx_new),
        .psi_hy_new(psi_hy_new),
        .wr_package(psi_const_write_r[EXT_DELAY-1])
    );

    compute_array u_compute_array
    (
        .clk(clk),
        .ez_in(ez_stencil_r),
        .hx_in(hx_stencil_r),
        .hy_in(hy_stencil_r),
        .psi_e_x(psi_e_x),
        .psi_e_y(psi_e_y),
        .psi_hx(psi_hx),
        .psi_hy(psi_hy),
        .source_values(source_values),
        .source_selects(source_selects),
        .ez_new(ez_new),
        .hx_new(hx_new),
        .hy_new(hy_new),
        .psi_e_x_new(psi_e_x_new),
        .psi_e_y_new(psi_e_y_new),
        .psi_hx_new(psi_hx_new),
        .psi_hy_new(psi_hy_new)
    );

endmodule