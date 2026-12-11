`timescale 1ns / 1ps


// This module takes the field and field constant data grabbed from the URAMs in field_store, and groups
// them up into packages for each individual one of the 48 calculations. This also involves holding certain
// values from the previous 4x4 step of the pass for the next step, and holding others for 64 steps from then.
// For more details on this please consult the diagrams in the repo.
module stencil_window import fdtd_pkg::*;
    (
    input logic clk,
    
    // in at LAT_URAM:
    // from field_store:
    input field_data_t field_data,
    input const_data_t const_data,
    // from calc_control:
    input ez_edge_t ez_edge,
    
    // out at LAT_URAM + LAT_STENCIL
    output ez_calc_in_t ez_stencil,
    output hx_calc_in_t hx_stencil,
    output hy_calc_in_t hy_stencil
    );
    
    
    shift_register #(.WIDTH(FIELD_W*4), .DEPTH(HX_UP_E_OFFSET)) upper_hx_reg
    (
        .clk(clk),
        .rst(ez_edge.first_row_ez),
        .data_in(field_data.hx[0:1]), //This the bottom Hx values since it uses the +1 row offset rd address during E
        .data_out({ez_stencil[0].hx_up, ez_stencil[1].hx_up, ez_stencil[2].hx_up, ez_stencil[3].hx_up})
    );
        
    shift_register #(.WIDTH(FIELD_W*4), .DEPTH(HX_UP_E_OFFSET)) upper_ez_reg
    (
        .clk(clk),
        .rst(1'b0), //don't care what enters for uppermost Hx update, since Da,Db = 0 so no change no matter what.
                    //could cause issues in sim though, keep in mind
        .data_in({field_data.ez[4].second, field_data.ez[5].second, field_data.ez[6].second, field_data.ez[7].second}),
        .data_out({hx_stencil[0].ez_up, hx_stencil[1].ez_up, hx_stencil[2].ez_up, hx_stencil[3].ez_up})
    );
    
    
    // hook up signals for ez_stencil
    always_ff @(posedge clk) begin
        
        // arrange hy values for non edge case E cells
        for(int i = 1; i < 4; i++) begin
            // arrange the left hy values to the 3 rightmost columns
            ez_stencil[i].hy_left <= field_data.hy[i].first;
            ez_stencil[i+4].hy_left <= field_data.hy[i].second;
            ez_stencil[i+8].hy_left <= field_data.hy[i+4].first;
            ez_stencil[i+12].hy_left <= field_data.hy[i+4].second;
            
            // arrange the right hy values to the 3 leftmost columns
            ez_stencil[i-1].hy_right <= field_data.hy[i].first;
            ez_stencil[i+3].hy_right <= field_data.hy[i].second;
            ez_stencil[i+7].hy_right <= field_data.hy[i+4].first;
            ez_stencil[i+11].hy_right <= field_data.hy[i+4].second;
        end
        
        // arrange rightmost hy values (coming from the "left" of the hy array)
        {ez_stencil[3].hy_right, ez_stencil[7].hy_right} <= field_data.hy[0];
        {ez_stencil[11].hy_right, ez_stencil[15].hy_right} <= field_data.hy[4];
        
        // arrange leftmost hy values using rightmost from previous cycle, need to force zeros for first cell
        if(ez_edge.first_cell_ez) {ez_stencil[0].hy_left, ez_stencil[4].hy_left,
                                        ez_stencil[8].hy_left, ez_stencil[12].hy_left}
                                        <= 108'b0;
        else {ez_stencil[0].hy_left, ez_stencil[4].hy_left, ez_stencil[8].hy_left, ez_stencil[12].hy_left}
             <= {ez_stencil[3].hy_right, ez_stencil[7].hy_right, ez_stencil[11].hy_right, ez_stencil[15].hy_right};
             
        
        // arrange hx for non edge case E cells
        // 4,5 <- 2  6,7 <- 3    8,9 <- 4    10,11 <- 5  12,13 <- 6  14,15 <- 7 for hx_up, shift ez_stencil index down 4 for hx_down
        for(int i = 2; i < 8; i++) begin
            {ez_stencil[2*i].hx_up, ez_stencil[(2*i)+1].hx_up} <= {field_data.hx[i].first, field_data.hx[i].second};
            {ez_stencil[(2*i)-4].hx_bot, ez_stencil[(2*i)-3].hx_bot} <= {field_data.hx[i].first, field_data.hx[i].second};
        end
        
        // arrange very bottom hx, top already done by shift register instantiation
        {ez_stencil[12].hx_bot, ez_stencil[13].hx_bot} <= {field_data.hx[0].first, field_data.hx[0].second};
        {ez_stencil[14].hx_bot, ez_stencil[15].hx_bot} <= {field_data.hx[1].first, field_data.hx[1].second};
        
        // arrange Ez values and constants
        for(int i = 0; i < 4; i++) begin
            ez_stencil[i].ez <= field_data.ez[i].first;
            ez_stencil[i+4].ez <= field_data.ez[i].second;
            ez_stencil[i+8].ez <= field_data.ez[i+4].first;
            ez_stencil[i+12].ez <= field_data.ez[i+4].second;
            
            ez_stencil[i].ca <= const_data.ez[i].ca_first;
            ez_stencil[i+4].ca <= const_data.ez[i].ca_second;
            ez_stencil[i+8].ca <= const_data.ez[i+4].ca_first;
            ez_stencil[i+12].ca <= const_data.ez[i+4].ca_second;
            
            ez_stencil[i].cb <= const_data.ez[i].cb_first;
            ez_stencil[i+4].cb <= const_data.ez[i].cb_second;
            ez_stencil[i+8].cb <= const_data.ez[i+4].cb_first;
            ez_stencil[i+12].cb <= const_data.ez[i+4].cb_second;
        end
    end
    
    
    
    // hook up signals for hx_stencil
    always_ff @(posedge clk) begin
        
        // arrange E values for non edge case hx, edge case already handled by shift register instance above
        for(int i = 0; i < 4; i++) begin
            hx_stencil[i+4].ez_up <= field_data.ez[i].first;
            hx_stencil[i+8].ez_up <= field_data.ez[i].second;
            hx_stencil[i+12].ez_up <= field_data.ez[i+4].first;
            
            hx_stencil[i].ez_bot <= field_data.ez[i].first;
            hx_stencil[i+4].ez_bot <= field_data.ez[i].second;
            hx_stencil[i+8].ez_bot <= field_data.ez[i+4].first;
            hx_stencil[i+12].ez_bot <= field_data.ez[i+4].second;
        end
        
        // arrange old Hx and Da, Db, should be straightforward
        for(int i = 0; i < 8; i++) begin
            hx_stencil[i*2].hx <= field_data.hx[i].first;
            hx_stencil[(i*2)+1].hx <= field_data.hx[i].second;
            
            hx_stencil[i*2].da <= const_data.hx[i].ca_first;
            hx_stencil[(i*2)+1].da <= const_data.hx[i].ca_second;
            
            hx_stencil[i*2].db <= const_data.hx[i].cb_first;
            hx_stencil[(i*2)+1].db <= const_data.hx[i].cb_second;
        end
        
    end
    
    
    
    // hook up signals for hy_stencil
    always_ff @(posedge clk) begin
        // handle left edge E
        for(int i = 0; i < 4; i++) begin
            hy_stencil[i*4].ez_left <= hy_stencil[(i*4)+3].ez_right;
        end
        
        // main left cases
        for(int i = 0; i < 3; i++) begin
            hy_stencil[i+1].ez_left <= field_data.ez[i].first;
            hy_stencil[i+5].ez_left <= field_data.ez[i].second;
            hy_stencil[i+9].ez_left <= field_data.ez[i+4].first;
            hy_stencil[i+13].ez_left <= field_data.ez[i+4].second;
        end
        
        // all right cases
        for(int i = 0; i < 4; i++) begin
            hy_stencil[i].ez_right <= field_data.ez[i].first;
            hy_stencil[i+4].ez_right <= field_data.ez[i].second;
            hy_stencil[i+8].ez_right <= field_data.ez[i+4].first;
            hy_stencil[i+12].ez_right <= field_data.ez[i+4].second;
        end
        
        // old hy, da, Db
        for(int i = 0; i < 4; i++) begin
            hy_stencil[i].hy <= field_data.hy[i].first;
            hy_stencil[i+4].hy <= field_data.hy[i].second;
            hy_stencil[i+8].hy <= field_data.hy[i+4].first;
            hy_stencil[i+12].hy <= field_data.hy[i+4].second;
            
            hy_stencil[i].da <= const_data.hy[i].ca_first;
            hy_stencil[i+4].da <= const_data.hy[i].ca_second;
            hy_stencil[i+8].da <= const_data.hy[i+4].ca_first;
            hy_stencil[i+12].da <= const_data.hy[i+4].ca_second;
            
            hy_stencil[i].db <= const_data.hy[i].cb_first;
            hy_stencil[i+4].db <= const_data.hy[i].cb_second;
            hy_stencil[i+8].db <= const_data.hy[i+4].cb_first;
            hy_stencil[i+12].db <= const_data.hy[i+4].cb_second;
        end
        
    end
    
    
    
endmodule
