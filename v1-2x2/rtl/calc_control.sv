`timescale 1ns / 1ps



//Handles read and write addresses for all stages, and special edge cases, as well as certain signals
//used by the AXI Lite wrapper module.
//Read addresses are used as the reference for 0 latency, write signals leave 8 cycles later. 
//Signals to denote first row and first cell (used to mux in zeros instead of junk data sitting in shift registers)
//are delayed 4 cycles to match when that data should be leaving the shift registers.
module calc_control #(parameter PIPELINE_LATENCY = 8)
    (
    input logic clk, init_calc,
    input logic [19:0] num_steps,
    output logic [13:0] calc_r_addr, hx_up_r_addr, hy_left_r_addr, calc_w_addr,
    output logic busy, e_w_en, h_w_en, first_row_ez, first_cell_ez
    );
    
    logic state; //state = 0 when doing H, 1 when doing E.
    logic [19:0] steps_left;
    
    logic [13:0] w_addr_reg [0:PIPELINE_LATENCY-1];
    logic e_en_reg [0:PIPELINE_LATENCY-1];
    logic h_en_reg [0:PIPELINE_LATENCY-1];
    logic done_reg [0:PIPELINE_LATENCY-1];
    
    //need to delay for 5 cycles so that the zeros coming asynchronously from shift register match the actual cell coming from URAM
    logic frow_reg [0:4]; 
    //same thing, need to have a separate signal that triggers for one cycle at start of E phase
    logic fcell_reg [0:4];
    
    assign calc_w_addr = w_addr_reg[PIPELINE_LATENCY-1];
    
    assign e_w_en = e_en_reg[PIPELINE_LATENCY-1];
    assign h_w_en = h_en_reg[PIPELINE_LATENCY-1];
    
    assign first_row_ez = frow_reg[4];
    assign first_cell_ez = fcell_reg[4];
    
    logic running = 1'b0; //extra logic so that you don't have to rely on upper module perfectly handling the enables
    logic busy_r = 1'b0;
    assign busy = busy_r;

    always_ff @(posedge clk) begin
        //always increment the address unless overriden
        calc_r_addr <= calc_r_addr + 1;
        done_reg[0] <= 0;
        e_en_reg[0] <= state & running;
        h_en_reg[0] <= ~state & running;
        fcell_reg[0] <= 0;
        
        //start calculation loop when init_calc goes high for a cycle
        if(init_calc == 1) begin
            state <= 0;
            calc_r_addr <= 0;
            steps_left <= num_steps;
            running <= 1;
            busy_r <= 1;
        end
        else if(done_reg[PIPELINE_LATENCY-1] == 1) busy_r <= 0;
        
        if(calc_r_addr[6:0] == 127) frow_reg[0] <= 0; //stops the first row signal when the first row ends
        
        if(calc_r_addr == 16383) begin
            //checks if all cycles are done
            if((steps_left == 1) && (state == 1)) begin
                done_reg[0] <= 1;
                
                //set the enables to 0, theoretically if higher level stuff is managed properly shouldn't matter,
                //but this makes sure you don't end up with an extra write occuring if the upstream stuff is off.
                running <= 0;
            end
            //if not start next cycle
            else begin
                calc_r_addr <= 0;
                state <= ~state;
                if(state == 1) steps_left <= steps_left - 1;
                if(state == 0) begin
                    frow_reg[0] <= 1; //grab zeros for first row of Ez calcs
                    fcell_reg[0] <= 1;
                end
            end
        end
        
        
        //handle keeping the write signals pipelined alongside the data
        w_addr_reg[0] <= calc_r_addr;
        for (int i = 1; i < PIPELINE_LATENCY; i++) begin
            w_addr_reg[i] <= w_addr_reg[i-1];
            e_en_reg[i] <= e_en_reg[i-1];
            h_en_reg[i] <= h_en_reg[i-1];
            done_reg[i] <= done_reg[i-1];
        end
        
        for (int i = 1; i < 5; i++) begin
            frow_reg[i] <= frow_reg[i-1];
            fcell_reg[i] <= fcell_reg[i-1];
        end
        
    end
    
    //hx up and hy left grabbed need to be offset during E calcs
    always_comb begin
        if(state == 0) begin
            hx_up_r_addr = calc_r_addr;
            hy_left_r_addr = calc_r_addr;
        end
        else begin 
            hx_up_r_addr = calc_r_addr + 128;
            hy_left_r_addr = calc_r_addr + 1;
        end
    end
    
    
    
endmodule
