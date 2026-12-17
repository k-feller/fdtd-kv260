`timescale 1ns / 1ps


// This module generates the addresses and other control signals that are used during the calculation cycle.
// (selecting between the external write enables and addresses and the ones coming from this module occurs 
// inside the field_store and pml_store modules, they use the busy flag output by this module to decide when
// the external read and write signals are used.
// The signals ez_edge, boundary, and psi_rst are used to handle special cases, rd_addr_field also includes
// single row and single cell offset addresses for special cases.
// For more detail on these edge cases and signals please consult the signals table and diagrams
// One very important note: boundary.x and the .x psi addresses are used for e_x and hy, the .y's are
// used for e_y and h_x. wr_en_psi specifies the field coordinate pair so it is as expected.
module calc_control import fdtd_pkg::*;
    (
    input logic clk,
    
    input start_t start_package,
    
    // latency reference (0)
    output logic busy, // lasts until LAT_TOTAL
    output rd_addr_field_t rd_addr_field,
    output logic reading,
    output logic [11:0] source_addr,
    output logic [3:0] source_recur,
    output logic source_done, //true when done with first 4096 steps
    
    // PSI_RD_TIME (LAT_URAM + LAT_STENCIL - LAT_BRAM) (2)
    output psi_addr_t rd_addr_psi,
    
    // LAT_URAM (3)
    output ez_edge_t ez_edge,
    // LAT_PML_IDX (LAT_URAM + LAT_STENCIL - 1) (3)
    output pml_index_t pml_index,
    output boundary_t boundary,
    output logic psi_rst,
    
    // LAT_PSI (8)
    output psi_addr_t wr_addr_psi,
    output psi_wr_en_t wr_en_psi,
    
    // LAT_TOTAL (11) (3 URAM, 1 STENCIL, 7 CALC)
    output field_write_t field_write_signals,
    output logic writing
    );
    
    
    logic [ADDR_W-1:0] base_address;
    logic phase; // 0 during H, 1 during E
    logic first_cell;
    logic first_row = 1'b0;
    
    // address offsets, registered on both ends, should be more than fast enough
    always_comb begin
        rd_addr_field.base = base_address;
        if(phase) begin
            rd_addr_field.hy0 = base_address + 1;
            rd_addr_field.hx0 = base_address + 64;
        end
        else begin
            rd_addr_field.hy0 = base_address;
            rd_addr_field.hx0 = base_address;
        end
    end
    

    
    // register all the signals according to latency parameters, might have to adjust if some of the signals
    // inherently get decided later than others, hopefully not to keep things easy to track though.
    
    ez_edge_t ez_edge_reg [0:LAT_URAM-1];
    assign ez_edge = ez_edge_reg[LAT_URAM-1];
    
    (* max_fanout = 32 *) pml_index_t pml_index_reg [0:LAT_PML_IDX-1];
    (* max_fanout = 32 *) boundary_t boundary_reg [0:LAT_PSI-1]; //extend to LAT_PSI since used for write enables
    assign pml_index = pml_index_reg[LAT_PML_IDX-1];
    assign boundary = boundary_reg[LAT_PML_IDX-1];
    
    // index 0 is aligned with base_address, so this is one longer
    logic psi_rst_reg [0:LAT_PML_IDX];
    assign psi_rst = psi_rst_reg[LAT_PML_IDX];    
    
    block_addr_t field_wr_addr_reg [0:LAT_TOTAL-1];
    assign field_write_signals.wr_addr = field_wr_addr_reg[LAT_TOTAL-1];
    
    // loops for these registers got moved into the main always_ff block at the bottom
    // to make sure it works in sim, since they're assigned with non constants.
    
    
    
    // logic for setting the above signals and the rest of the signals that don't fit in with the same timings
    
    logic [NUM_STEPS_W-1:0] steps_left;
    
    // reading is high from first field read address to last, doesn't encompass psi but doesn't matter,
    // just intended to be a signal to use with for busy signal
    (* max_fanout = 32 *) logic reading_reg = 1'b0;
    assign reading = reading_reg;
    (* max_fanout = 32 *) logic writing_reg [0:LAT_TOTAL-1] = '{default: 1'b0}; // writing_reg[LAT_PSI-1] should be used for psi write enables
    assign writing = writing_reg[LAT_TOTAL-1];
    assign busy = reading || writing;
    
    
    //need a delayed phase value for the write enables.
    logic phase_reg [0:LAT_TOTAL-1];
    
    //field write enables, registered to fix timing
    always_ff @(posedge clk) begin
        field_write_signals.e_en <= phase_reg[LAT_TOTAL-2] && writing_reg[LAT_TOTAL-2];
        field_write_signals.h_en <= ~phase_reg[LAT_TOTAL-2] && writing_reg[LAT_TOTAL-2];
    end
    
    //psi write enables, registered to fix timing
    always_ff @(posedge clk) begin
        wr_en_psi.e_x <= phase_reg[LAT_PSI-2] && writing_reg[LAT_PSI-2] && boundary_reg[LAT_PSI-2].x;
        wr_en_psi.e_y <= phase_reg[LAT_PSI-2] && writing_reg[LAT_PSI-2] && boundary_reg[LAT_PSI-2].y;
        wr_en_psi.hx  <= ~phase_reg[LAT_PSI-2] && writing_reg[LAT_PSI-2] && boundary_reg[LAT_PSI-2].y;
        wr_en_psi.hy  <= ~phase_reg[LAT_PSI-2] && writing_reg[LAT_PSI-2] && boundary_reg[LAT_PSI-2].x;
    end
    
    // need these values to initialize addresses to 0, don't need a reset on initialize since
    // counter is gated to only increment during calcs, and should wrap around properly to 0
    // at the end of each sim.
    psi_addr_t rd_addr_psi_c = '0, wr_addr_psi_c = '0; 
    
    assign rd_addr_psi = rd_addr_psi_c;
    assign wr_addr_psi = wr_addr_psi_c;
    
    
    // the signals pipelined need to be determined by a different synchronous signal beloww
    // (for instance, if any of the signals above are based off base_address, reading etc. then
    // the timing works, if not, then need to modify the code correspondingly).
    always_ff @(posedge clk) begin
        
        // pipelining signals    
        for(int i = 0; i < LAT_URAM-1; i++) 
            ez_edge_reg[i+1] <= ez_edge_reg[i];
        
        for(int i = 0; i < LAT_PML_IDX-1; i++)
            pml_index_reg[i+1] <= pml_index_reg[i];
        
        for(int i = 0; i < LAT_PML_IDX; i++)
            psi_rst_reg[i+1] <= psi_rst_reg[i];
        
        for(int i = 0; i < LAT_PSI-1; i++) 
            boundary_reg[i+1] <= boundary_reg[i];
        
        for(int i = 0; i < LAT_TOTAL-1; i++) 
            field_wr_addr_reg[i+1] <= field_wr_addr_reg[i];
        
        phase_reg[0] <= phase;
        for(int i = 0; i < LAT_TOTAL-1; i++) begin
            phase_reg[i+1] <= phase_reg[i];
        end
        
        
        for(int i = 0; i < LAT_TOTAL-1; i++) begin
            writing_reg[i+1] <= writing_reg[i];
        end
        
        // default behaviors each step, some may never be overriden
        base_address <= base_address + 1;
        field_wr_addr_reg[0] <= base_address;
        first_cell <= 0; //other than on switch to E phase should be low
        writing_reg[0] <= reading_reg;
        ez_edge_reg[0].first_cell_ez <= first_cell;
        ez_edge_reg[0].first_row_ez <= first_row;
        
        
        //drop first_row after 64 cycles, needs to be before init_calc and phase blocks to be overriden
        if(base_address[5:0] == 6'b111111) first_row <= 0;
        
        
        // at end of sweep, needs to get overriden by init_calc block as well
        if(base_address == 4095) begin
            phase <= ~phase;
            
            //if just finished H pass, set first cell and first row high
            if(phase == 0) begin
                first_cell <= 1;
                first_row <= 1;
            end
            
            // check if just finished E pass (second of two half steps)
            if(phase == 1) begin
                steps_left <= steps_left - 1;
                source_addr <= source_addr + 1; // needs to not trigger early, late is fine
                if(source_addr == 4095) source_done <= 1; //done with 4096 steps
                // if psi_rst was high from new calc, drop it
                psi_rst_reg[0] <= 0;
                
                // check if all steps are done
                if(steps_left == 1) begin 
                    reading_reg <= 0;
                end
            end
        end
        
        
        // start sim
        if(start_package.init_calc) begin
            steps_left <= start_package.num_steps;
            reading_reg <= 1;
            base_address <= 0;
            phase <= 0; // starts on H phase
            source_recur <= start_package.source_recur;
            source_done <= 1'b0;
            
            source_addr <= 0;
            
            // should be unnecessary if logic works properly, uncomment to test if needed
            //rd_addr_psi.x <= 0;
            //rd_addr_psi.y <= 0;
            //wr_addr_psi.x <= 0;
            //wr_addr_psi.y <= 0;
            
            // if starting new calculation, not just resuming
            if(start_package.new_calc) psi_rst_reg[0] <= 1;
            else psi_rst_reg[0] <= 0;
            
        end
        
    
        
        // handle PML boundary logic
            
        // x boundary
        // boundary.x is true for when within x index 0-3 or 60-63
        boundary_reg[0].x <= (base_address[5:2] == 4'b0000 || base_address[5:2] == 4'b1111);
        // pml_index.x follows x indices 0-3 and 60-63, don't care what it does in between, boundary.x catches that
        pml_index_reg[0].x <= base_address[2:0];
        
        // y boundary, same logic as x boundary but for y index (most significant 6 bits of address)
        boundary_reg[0].y <= (base_address[11:8] == 4'b0000 || base_address[11:8] == 4'b1111);
        pml_index_reg[0].y <= base_address[8:6];
        
        // exactly 512 psi addresses, so should wrap around properly. not using PSI_RD_TIME-2/LAT_PSI-2 even
        // though that seems like it aligns since this is to increment for the next read, not the "current" one.
        if (writing_reg[PSI_RD_TIME-1] && boundary_reg[PSI_RD_TIME-1].x) rd_addr_psi_c.x <= rd_addr_psi_c.x + 1;
        if (writing_reg[PSI_RD_TIME-1] && boundary_reg[PSI_RD_TIME-1].y) rd_addr_psi_c.y <= rd_addr_psi_c.y + 1;
        if (writing_reg[LAT_PSI-1] && boundary_reg[LAT_PSI-1].x) wr_addr_psi_c.x <= wr_addr_psi_c.x + 1;
        if (writing_reg[LAT_PSI-1] && boundary_reg[LAT_PSI-1].y) wr_addr_psi_c.y <= wr_addr_psi_c.y + 1;
        
    end
    
    
endmodule
