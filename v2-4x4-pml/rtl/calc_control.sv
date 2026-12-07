`timescale 1ns / 1ps


// This module generates the addresses and other control signals that are used during the calculation cycle.
// (selecting between the external write enables and addresses and the ones coming from this module occurs 
// inside the field_store and pml_store modules, they use the busy flag output by this module to decide when
// the external read and write signals are used.
// The signals ez_edge, boundary, and psi_rst are used to handle special cases, rd_addr_field also includes
// single row and single cell offset addresses for special cases.
// For more detail on these edge cases and signals please consult the signals table and diagrams
module calc_control(
    input logic clk,
    
    input start_t start_package,
    
    // latency reference (0)
    output logic busy, // lasts until LAT_TOTAL
    output rd_addr_field_t rd_addr_field,
    
    // PSI_RD_TIME (LAT_URAM + LAT_STENCIL - LAT_BRAM) (2)
    output psi_addr_t rd_addr_psi,
    
    // LAT_URAM (3)
    ez_edge_t ez_edge,
    // LAT_PML_IDX (LAT_URAM + LAT_STENCIL - 1) (3)
    output pml_index_t pml_index,
    output boundary_t boundary,
    output logic psi_rst,
    
    // LAT_PSI (8)
    output psi_addr_t wr_addr_psi,
    output psi_wr_en_t wr_en_psi,
    
    // LAT_TOTAL (11) (3 URAM, 1 STENCIL, 7 CALC)
    output field_write_t field_write_signals,
    );
    
    
    logic [ADDR_W-1:0] base_address;
    logic phase; // 0 during H, 1 during E
    logic first_cell, first_row;
    
    // address offsets, registered on both ends, should be more than fast enough
    always_comb begin
        rd_addr_field.base = base_address;
        if(phase) begin
            if(first_cell) rd_addr_field.hy0 = base_address + 1;
            if(first_row) rd_addr_field.hx0 = base_address + 64;
        end
        else begin
            rd_addr_field.hy0 = base_address;
            rd_addr_field.hx0 = base_address;
        end
    end
    
    
    // register all the signals according to latency parameters, might have to adjust if some of the signals
    // inherently get decided later than others, hopefully not to keep things easy to track though.
    
    psi_addr_t rd_addr_psi_reg [0:PSI_RD_TIME-1];
    assign rd_addr_psi = rd_addr_psi_reg[PSI_RD_TIME-1];
    
    ez_edge_t ez_edge_reg [0:LAT_URAM-1];
    assign ez_edge = ez_edge_reg[LAT_URAM-1];
    
    pml_index_t pml_index_reg [0:LAT_PML_IDX-1];
    boundary_t boundary_reg, [0:LAT_PML_IDX-1];
    logic psi_rst_reg [0:LAT_PML_IDX-1];
    assign pml_index = pml_index_reg[LAT_PML_IDX-1];
    assign psi_rst = psi_rst_reg[0:LAT_PML_IDX-1];    
    
    psi_wr_en_t wr_en_psi_reg [0:LAT_PSI-1];
    psi_addr_t wr_addr_psi_reg [0:LAT_PSI-1];
    assign wr_en_psi = wr_en_psi_reg[LAT_PSI-1];
    assign wr_addr_psi = wr_addr_psi_reg [LAT_PSI-1];
    
    field_write_t field_write_signals_reg [0:LAT_TOTAL-1];
    assign field_write_signals <= field_write_signals_reg [LAT_TOTAL-1];
    
    always_ff begin
        for(int i = 0; i < PSI_RD_TIME-1; i++) begin
            rd_addr_psi_reg[i+1] <= rd_addr_psi_reg[i];
        end
        
        for(int i = 0; i < LAT_URAM-1; i++) begin
            ez_edge_reg[i+1] <= ez_edge_reg[i];
        end
        
        for(int i = 0; i < LAT_PML_IDX-1; i++) begin
            pml_index_reg[i+1] <= pml_index_reg[i];
            boundary_reg[i+1] <= boundary_reg[i];
            psi_rst_reg[i+1] <= psi_rst_reg[i];
        end
        
        for(int i = 0; i < LAT_PSI-1; i++) begin
            wr_en_psi_reg[i+1] <= wr_en_psi_reg[i];
            wr_addr_psi_reg[i+1] <= wr_addr_psi_reg[i];
        end
        
        for(int i = 0; i < LAT_TOTAL-1; i++) begin
            field_write_signals_reg[i+1] <= field_write_signals_reg[i];
        end
    end
    
    
    
    // logic for setting the above signals and the rest of the signals that don't fit in with the same timings
    
    logic [NUM_STEPS_W-1:0] steps_left;
    
    // reading is high from first field read address to last, doesn't encompass psi but doesn't matter,
    // just intended to be a signal to use with for busy signal
    logic reading; 
    logic writing_reg [0:LAT_TOTAL-1]; // writing_reg[LAT_PSI-1] should be used for psi write enables
    assign busy = reading || writing_reg[LAT_TOTAL-1];
    
    
    
    always_ff @(posedge clk) begin
        // default behaviors each step, some may never be overriden
        base_address <= base_address + 1;
        field_write_signals_reg[0].e_en <= phase && reading;
        field_write_signals_reg[0].h_en <= ~phase && reading;
        boundary_reg[0].x <= 0;
        boundary_reg[0].y <= 0;
        first_cell <= 0; //other than on initialization and 
        
        
        // start sim
        if(start_package.init_calc) begin
            steps_left <= start_package.num_steps;
            reading <= 1;
            writing_reg[0] <= 1;
            base_address <= 0;
            phase <= 0; // starts on H phase
            first_cell <= 1;
            first_row <= 1;
        end
        
        
        
        //handle PML boundary logic
            
        //x boundary
        //boundary.x is true for when within x index 0-3 or 60-63
        boundary_reg[0].x <= (base_address[5:2] == 4'b0000 || base_address[5:2] == 4'b1111);
        //pml_index.x follows x indices 0-3 and 60-63, don't care what it does in between, boundary.x catches that
        pml_index_reg[0].x <= base_address[2:0];
        
        //y boundary, same logic as x boundary but for y index (most significant 6 bits of address)
        boundary_reg[0].y <= (base_address[11:8] == 4'b0000 || base_address[11:8] == 4'b1111);
        pml_index_reg[0].y <= base_address[8:6];
        
    end
    
    
endmodule
