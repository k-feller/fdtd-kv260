`timescale 1ns / 1ps


// this module keeps track of the read address and read select to
// send to fdtd_core, it also uses credits to ensure the FIFO always
// has space to accept data (stops incrementing address/select when
// it cannot guarantee space in the FIFO for any further data.
// also tells the FIFO when to actually absorb the data
module read_control import fdtd_pkg::*;
    #(
    // depth of FIFO
    parameter int CREDITS = 16,
    // currently 10, might trim if remove some registers in fdtd_core
    parameter int RD_LATENCY = 10,
    parameter int N_SEL = 24
    )
    (
    input logic clk, 
    input logic rst_reads, //if something goes wrong on PS side, can reset this module,
                           //should be asserted along with clear input of fifo,
                           //rst of upsizer
    input logic start_read, //asserted for just 1 cycle
    input logic core_busy, //busy signal from fdtd_core
    input logic credit_return, //gives a credit back when fifo sends data to upsizer
    output host_rd_t read_package, //formatted data sent to fdtd_core
    //signal that tracks data coming from URAM, to tell FIFO when it arrives
    output logic data_valid, 
    //signal to denote that this module is still sending out addresses
    output logic active,
    //signal to denote that this module is ready to start again (nothing still traveling)
    output logic idle
    );
    
    logic [RD_SEL_W-1:0] sel = '0;
    logic [ADDR_W-1:0] addr = '0;
    logic [$clog2(CREDITS + 1)-1:0] outstanding = '0; //number of values in FIFO + in transit
    logic active_r = 1'b0;
    assign active = active_r;
    assign idle = !active_r && (outstanding == 0);
    
    //keeps incrementing address and triggers valid when there will be space for data in the FIFO
    logic send_data;
    assign send_data = active_r && (outstanding < CREDITS);
    
    //holds valid signals alongside the read output pipeline so they arrive to FIFO together
    logic [0:RD_LATENCY] valid_reg = '0;
    assign data_valid = valid_reg[RD_LATENCY];
    
    always_ff @(posedge clk) begin
        valid_reg[0] <= send_data;
        for (int i = 0; i < RD_LATENCY; i++) valid_reg[i+1] <= valid_reg[i];

        // exactly one of these four cases changes the count
        case ({send_data, credit_return})
            2'b10: outstanding <= outstanding + 1;
            2'b01: outstanding <= outstanding - 1;
            //if fifo takes in and spits out data together, or neither
            default: outstanding <= outstanding; 
        endcase

        if (send_data) begin
            read_package.rd_addr <= addr;
            read_package.rd_sel <= sel;
            addr <= addr + 1; //wraps by itself
            if (addr == ADDR_LAST) begin
                if (sel == N_SEL - 1) active_r <= 1'b0;
                else sel <= sel + 1;
            end
        end

        if (start_read && idle && !core_busy) begin
            active_r <= 1'b1;
            sel <= '0;
            addr <= '0;
        end
        
        if(rst_reads) begin
            outstanding <= '0;
            addr <= '0;
            sel <= 1'b0;
            valid_reg <= '0;
            active_r <= 1'b0;
        end
    end
    
endmodule
