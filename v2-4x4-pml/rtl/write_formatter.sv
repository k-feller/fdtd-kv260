`timescale 1ns / 1ps


// located below downsize_128_to_72, takes the 72 bit values and handles
// where to put them, purely based on counters kept within this module,
// all URAMs must be written to sequentially, no option to only write to
// one or the other, so the moment it sees valid the first time it writes
// from the first URAM all the way through the last, then the first valid
// it sees after completing that entire write it starts again. rst_writes
// is to be asserted from PS each time it wants to do a new write, originally
// was just a way to keep this module from getting stuck if a write got aborted,
// but write_done needs to stay high until the PS actually notices it so
// it's now only reset by rst_writes, so rst_writes is now required.
module write_formatter import fdtd_pkg::*;
    (
    input logic clk, rst_writes,
    //upstream with downsizer
    output logic rst_downsizer,
    input logic [71:0] m_tdata,
    input logic m_tvalid,
    
    //tells the PS it can start sim, latency to get to the URAM should be
    //well under the latency from initializing to "writing" going high,
    //and there's no stalls below this, so no need to delay this signal
    output logic write_done = 1'b0, 
    output host_wr_t write_package
    );

    logic [5:0] wr_sel_counter = '0;
    logic [11:0] wr_addr_counter = '0;

    
    always_ff @(posedge clk) begin
        rst_downsizer <= 1'b0;
        
        if(m_tvalid) begin
            write_package.wr_data <= m_tdata;
            write_package.wr_en <= 1'b1;
            write_package.wr_addr <= wr_addr_counter;
            write_package.wr_sel <= wr_sel_counter;
            wr_addr_counter <= wr_addr_counter + 1;
            if(wr_addr_counter == 4095) begin
                if(wr_sel_counter == 41) begin 
                    wr_sel_counter <= 0; //addr already wraps around to 0
                    rst_downsizer <= 1'b1;
                    write_done <= 1'b1;
                end
                else begin 
                    wr_sel_counter <= wr_sel_counter + 1;
                end
            end
        end
        else begin 
            write_package.wr_en <= 1'b0;
        end
        
        // to do new write
        if(rst_writes) begin
            wr_sel_counter <= 0;
            wr_addr_counter <= 0;
            rst_downsizer <= 1'b1;
            write_done <= 1'b0;
        end
    end
    
    
endmodule
