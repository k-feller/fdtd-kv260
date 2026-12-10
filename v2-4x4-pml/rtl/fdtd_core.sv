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

    // calc_control outputs
    rd_addr_field_t rd_addr_field;
    psi_addr_t rd_addr_psi, wr_addr_psi;
    ez_edge_t ez_edge;
    pml_index_t pml_index;
    boundary_t boundary;
    logic psi_rst;
    psi_wr_en_t wr_en_psi;
    field_write_t field_write_signals;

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


    calc_control u_calc_control
    (
        .clk(clk),
        .start_package(start_package),
        .busy(busy),
        .rd_addr_field(rd_addr_field),
        .rd_addr_psi(rd_addr_psi),
        .ez_edge(ez_edge),
        .pml_index(pml_index),
        .boundary(boundary),
        .psi_rst(psi_rst),
        .wr_addr_psi(wr_addr_psi),
        .wr_en_psi(wr_en_psi),
        .field_write_signals(field_write_signals)
    );

    field_store u_field_store
    (
        .clk(clk),
        .rd_addr(rd_addr_field),
        .busy(busy),
        .field_data(field_data),
        .const_data(const_data),
        .write_signals(field_write_signals),
        .ez_new(ez_new),
        .hx_new(hx_new),
        .hy_new(hy_new),
        .write_package(write_package),
        .read_package(read_package),
        .ext_rd_data(ext_rd_data)
    );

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
        .wr_package(psi_const_write)
    );

    compute_array u_compute_array
    (
        .clk(clk),
        .ez_in(ez_stencil),
        .hx_in(hx_stencil),
        .hy_in(hy_stencil),
        .psi_e_x(psi_e_x),
        .psi_e_y(psi_e_y),
        .psi_hx(psi_hx),
        .psi_hy(psi_hy),
        .ez_new(ez_new),
        .hx_new(hx_new),
        .hy_new(hy_new),
        .psi_e_x_new(psi_e_x_new),
        .psi_e_y_new(psi_e_y_new),
        .psi_hx_new(psi_hx_new),
        .psi_hy_new(psi_hy_new)
    );

endmodule