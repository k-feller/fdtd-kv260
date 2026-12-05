`timescale 1ns / 1ps


//this testbench maps the .mem files directly onto memory in simulation (does not test interface with PS side)
//outputs .mem files of field memory blocks, also directly compares to python reference model outputs
module calc_top_tb;
    
    
    localparam string DATA_DIR = "PATH TO sim/mem/";
    
    
    
    //used for comparing at the end
    logic [71:0] ez_left_reference [0:16383], hy_left_reference [0:16383], hx_up_reference [0:16383],
                ez_right_reference [0:16383], hy_right_reference [0:16383], hx_bot_reference [0:16383];
    
    logic clk;
    logic calc_cycle, init_calc;
    logic ezl_ext_en, ezr_ext_en, hyl_ext_en, hyr_ext_en, hxu_ext_en, hxb_ext_en,
          ecl_w_en, ecr_w_en, hcl_w_en, hcr_w_en, hcu_w_en, hcb_w_en;
    logic [13:0] ext_r_addr, ext_w_addr;
    logic [19:0] num_steps;
    logic busy;
    logic [71:0] write_data;
    logic [3:0] uram_r_sel;
    logic [71:0] read_data;
    
    calc_top dut (
        .*
    );
    
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
    
    localparam int NUM_TEST_STEPS = 30; //match whatever used in python script
    
    
    
    initial begin
        //initialize inputs
        calc_cycle = 0;
        init_calc = 0;
        ezl_ext_en = 0; ezr_ext_en = 0;
        hyl_ext_en = 0; hyr_ext_en = 0;
        hxu_ext_en = 0; hxb_ext_en = 0;
        ext_r_addr = 0;
        ext_w_addr = 0;
        num_steps  = NUM_TEST_STEPS;
        write_data = 0;
        uram_r_sel = 0;
        
        //load script initial states into simulation directly
        $readmemb({DATA_DIR, "ez_left_init.mem"}, dut.ez_field_left.ram_block);
        $readmemb({DATA_DIR, "ez_right_init.mem"}, dut.ez_field_right.ram_block);
        $readmemb({DATA_DIR, "hy_left_init.mem"}, dut.hy_field_left.ram_block);
        $readmemb({DATA_DIR, "hy_right_init.mem"}, dut.hy_field_right.ram_block);
        $readmemb({DATA_DIR, "hx_top_init.mem"}, dut.hx_field_up.ram_block);
        $readmemb({DATA_DIR, "hx_bot_init.mem"}, dut.hx_field_bot.ram_block);
        
        $readmemb({DATA_DIR, "ez_c_left.mem"}, dut.ez_const_left.ram_block);
        $readmemb({DATA_DIR, "ez_c_right.mem"}, dut.ez_const_right.ram_block);
        $readmemb({DATA_DIR, "hy_c_left.mem"}, dut.hy_const_left.ram_block);
        $readmemb({DATA_DIR, "hy_c_right.mem"}, dut.hy_const_right.ram_block);
        $readmemb({DATA_DIR, "hx_c_top.mem"}, dut.hx_const_up.ram_block);
        $readmemb({DATA_DIR, "hx_c_bot.mem"}, dut.hx_const_bot.ram_block);
        
        
        
        #50;
        @(posedge clk);
        
        //unknowns will screw up the simulation, even though in reality the values read out by the shift register don't matter, so set to zeros at start
        for(int i = 0; i < 128; i++) begin
            dut.ez_row.line_buffer[i] = 54'b0;
        end
        
        calc_cycle = 1;
        
        //pulse init_calc for one cycle
        init_calc  = 1;
        @(posedge clk);
        init_calc  = 0;
        
        //wait for controller to top being busy
        wait(dut.calc_cycle_controller.busy == 0);
        
        #500;
    
        
        $readmemb({DATA_DIR, "ez_left_done.mem"}, ez_left_reference);
        $readmemb({DATA_DIR, "ez_right_done.mem"}, ez_right_reference);
        $readmemb({DATA_DIR, "hy_left_done.mem"}, hy_left_reference);
        $readmemb({DATA_DIR, "hy_right_done.mem"}, hy_right_reference);
        $readmemb({DATA_DIR, "hx_top_done.mem"}, hx_up_reference);
        $readmemb({DATA_DIR, "hx_bot_done.mem"}, hx_bot_reference);
        
        if (dut.ez_field_left.ram_block == ez_left_reference) begin
            $display("ez left match");
        end else begin
            $display("ez left mismatch");
        end
        
        if (dut.ez_field_right.ram_block == ez_right_reference) begin
            $display("ez right match");
        end else begin
            $display("ez right mismatch");
        end
        
        if (dut.hy_field_left.ram_block == hy_left_reference) begin
            $display("hy left match");
        end else begin
            $display("hy left mismatch");
        end
        
        if (dut.hy_field_right.ram_block == hy_right_reference) begin
            $display("hy right match");
        end else begin
            $display("hy right mismatch");
        end
        
        if (dut.hx_field_up.ram_block == hx_up_reference) begin
            $display("hx up match");
            end else begin
            $display("hx up mismatch");
        end
        
        if (dut.hx_field_bot.ram_block == hx_bot_reference) begin
            $display("hx bot match");
        end else begin
            $display("hx bot mismatch");
        end
        
        
        
        $writememb({DATA_DIR, "ez_left_testbench_output.mem"}, dut.ez_field_left.ram_block);
        $writememb({DATA_DIR, "ez_right_testbench_output.mem"}, dut.ez_field_right.ram_block);
        $writememb({DATA_DIR, "hy_left_testbench_output.mem"}, dut.hy_field_left.ram_block);
        $writememb({DATA_DIR, "hy_right_testbench_output.mem"}, dut.hy_field_right.ram_block);
        $writememb({DATA_DIR, "hx_top_testbench_output.mem"}, dut.hx_field_up.ram_block);
        $writememb({DATA_DIR, "hx_bot_testbench_output.mem"}, dut.hx_field_bot.ram_block);
        
        #500
        
        $stop;
        
    end
    
endmodule
