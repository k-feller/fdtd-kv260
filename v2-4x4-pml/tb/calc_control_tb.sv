`timescale 1ns / 1ps



module calc_control_tb; import fdtd_pkg::*;

    logic clk = 1'b0;
    start_t start_package = '0;
    logic busy, psi_rst;
    rd_addr_field_t rd_addr_field;
    psi_addr_t rd_addr_psi, wr_addr_psi;
    ez_edge_t ez_edge;
    pml_index_t pml_index;
    boundary_t boundary;
    psi_wr_en_t wr_en_psi;
    field_write_t field_write_signals;
    
    always #5 clk = ~clk;
    
    calc_control dut (.*);
    
    int total_cycles, cycle;
    
    int errors = 0;
    function automatic void log_error(string msg);
        $error("Cycle %0d: %s", cycle, msg);
        errors++;
    endfunction
    
    
    //make map of normal address to psi addresses
    int psi_addr_x [0:4095], psi_addr_y [0:4095];
    initial begin
        psi_addr_x[0] = 0;
        psi_addr_y[0] = 0;
        for (int i = 0; i < 4095; i++) begin
            if(i%4096%64 < 4 || i%4096%64 > 59) psi_addr_x[i+1] = psi_addr_x[i] + 1;
            else psi_addr_x[i+1] = psi_addr_x[i];
            if(i%4096/64 < 4 || i%4096/64 > 59) psi_addr_y[i+1] = psi_addr_y[i] + 1;
            else psi_addr_y[i+1] = psi_addr_y[i];
        end
    end
    
    // function to see if value actually needs to be read, before was just using busy
    // but that didn't work properly because on some overhangs the signals don't need to match.
    function automatic bit valid(int i);
        return i >= 0 && i < total_cycles;
    endfunction
    
    function automatic void checks(input bit new_calc);
        
        int i;
        i = cycle;
        
        // check busy signal
        if(busy !== (i < (total_cycles + LAT_TOTAL))) log_error("busy");
        
        // check field read addresses
        if(valid(i) && rd_addr_field.base !== i%4096) log_error("base field read address");
        if(valid(i) && rd_addr_field.hy0 !== (i%4096 + ((i%8192 > 4095) ? 1 : 0))%4096)
                    log_error("offset hy read address");
        if(valid(i) && rd_addr_field.hx0 !== (i%4096 + ((i%8192 > 4095) ? 64 : 0))%4096)
                    log_error("offset hx read address");
        
        // check psi read address
        i = cycle - PSI_RD_TIME;
        if(valid(i) && rd_addr_psi.x !== psi_addr_x[i%4096]) log_error("psi read address");
        if(valid(i) && rd_addr_psi.y !== psi_addr_y[i%4096]) log_error("psi read address");
        
        // check boundary signals for stencil_window
        i = cycle - LAT_URAM;
        if(valid(i) && ez_edge.first_cell_ez !== (i%8192 === 4096)) log_error("first cell signal");
        if(valid(i) && ez_edge.first_row_ez !== (i%8192 >= 4096 && i%8192 < 4160)) log_error("first row signal");
        
        // check signals pml_store only needs 1 cycle in advance
        i = cycle - LAT_PML_IDX;
        if(valid(i) && boundary.x !== (i%4096%64 < 4 || i%4096%64 > 59)) log_error("boundary signal x");
        if(valid(i) && boundary.y !== (i%4096/64 < 4 || i%4096/64 > 59)) log_error("boundary signal y");
        if(valid(i) && boundary.x && pml_index.x !== ((i%4096%64 < 4) ? i%4096%64 : i%4096%64 - 56))
                    log_error("x pml index");
        if(valid(i) && boundary.y && pml_index.y !== ((i%4096/64 < 4) ? i%4096/64 : i%4096/64 - 56)) 
                    log_error("y pml index");
        if(valid(i) && psi_rst !== (new_calc && i < 2*4096)) log_error("psi reset");
        
        // check psi write signals
        i = cycle - LAT_PSI;
        if(valid(i) && wr_addr_psi.x !== psi_addr_x[i%4096]) log_error("psi write address x");
        if(valid(i) && wr_addr_psi.y !== psi_addr_y[i%4096]) log_error("psi write address y");
        if(wr_en_psi.e_x !== (valid(i) && (i%4096%64 < 4 || i%4096%64 > 59) && (i%8192 > 4095))) 
                    log_error("psi write enable ez_x");
        if(wr_en_psi.e_y !== (valid(i) && (i%4096/64 < 4 || i%4096/64 > 59) && (i%8192 > 4095)))
                    log_error("psi write enable ez_y");
        if(wr_en_psi.hx !== (valid(i) && (i%4096%64 < 4 || i%4096%64 > 59) && (i%8192 < 4096)))
                    log_error("psi write enable hx");
        if(wr_en_psi.hy !== (valid(i) && (i%4096/64 < 4 || i%4096/64 > 59) && (i%8192 < 4096)))
                    log_error("psi write enable hy");
        
        // check field write signals
        i = cycle - LAT_TOTAL;
        if(valid(i) && field_write_signals.wr_addr !== i%4096) log_error("field write address");
        if(field_write_signals.h_en !== (valid(i) && (i%8192 < 4096))) log_error("field write enable h");
        if(field_write_signals.e_en !== (valid(i) && (i%8192 > 4095))) log_error("field write enable e");
        
    endfunction
    
    int run = 0;
    
    task automatic initialize_calc(int steps, bit new_calc);
        
        run = run + 1;
        $display("Run %0d", run);
        total_cycles = steps * 8192;
        
        // send signals to start sim
        @(posedge clk);
        start_package.init_calc <= 1;
        start_package.new_calc  <= new_calc;
        start_package.num_steps <= steps;
    
        @(posedge clk);
        start_package.init_calc <= 0;
        
        // I'll just add 30, LAT_TOTAL < 30 so makes sure stuff is fine afterwards as well
        for(cycle = 0; cycle < total_cycles + 30; cycle++) begin
            @(posedge clk);
            checks(new_calc);
        end
    endtask
    
    
    initial begin
        repeat (5) @(posedge clk);
        initialize_calc(1, 1);
        initialize_calc(5, 0);
        initialize_calc(4, 1);
        initialize_calc(1, 0);
        $display("Errors: %0d", errors);
        $finish;
    end
    
endmodule
