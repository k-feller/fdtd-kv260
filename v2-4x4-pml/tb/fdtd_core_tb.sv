`timescale 1ns / 1ps


// same as the calc_top_tb testbench from v1, loads the data directly into the URAMs,
// as well as the pml constants in this version, then outputs them after running so
// it can be used by python scripts to debug
module fdtd_core_tb; import fdtd_pkg::*;

    // Change to own path to run
    parameter string MEM_DIR = "C:/Users/kfeller/Documents/fpga_projects/fdtd_4x4_extra/mem/";

    // match whatever the python script used
    parameter int NUM_TEST_STEPS = 2;

    logic clk = 1'b0;
    start_t start_package = '0;
    host_wr_t write_package = '0;
    host_rd_t read_package = '0;
    field_pair_t ext_rd_data;
    psi_coef_wr_t psi_const_write = '0;
    logic busy;

    logic calc_done = 1'b0;

    always #5 clk = ~clk;

    fdtd_core dut (.*);


    // This generate block is written by AI (Claude) based off my previous v1 testbench
    // and having been given the hierarchy of the design.
    genvar k;
    generate
        // ---------------- Ez field URAMs: ez_field_0..7 ----------------
        for (k = 0; k < 4; k++) begin : load_ez
            initial begin
                $readmemb($sformatf("%sez_field_%0d.mem", MEM_DIR, k),
                          dut.u_field_store.gen_ez[k].ez_uram_up.uram_block);
                $readmemb($sformatf("%sez_field_%0d.mem", MEM_DIR, k+4),
                          dut.u_field_store.gen_ez[k].ez_uram_bot.uram_block);

                wait(calc_done);

                $writememb($sformatf("%sez_field_result_%0d.mem", MEM_DIR, k),
                           dut.u_field_store.gen_ez[k].ez_uram_up.uram_block);
                $writememb($sformatf("%sez_field_result_%0d.mem", MEM_DIR, k+4),
                           dut.u_field_store.gen_ez[k].ez_uram_bot.uram_block);
            end
        end

        // ---------------- Hy field URAMs: hy_field_0..7 ----------------
        // index 0 and 4 are the standalone "left" instances
        initial begin
            $readmemb($sformatf("%shy_field_0.mem", MEM_DIR), dut.u_field_store.hy_uram_up_l.uram_block);
            $readmemb($sformatf("%shy_field_4.mem", MEM_DIR), dut.u_field_store.hy_uram_bot_l.uram_block);

            wait(calc_done);

            $writememb($sformatf("%shy_field_result_0.mem", MEM_DIR), dut.u_field_store.hy_uram_up_l.uram_block);
            $writememb($sformatf("%shy_field_result_4.mem", MEM_DIR), dut.u_field_store.hy_uram_bot_l.uram_block);
        end
        for (k = 1; k < 4; k++) begin : load_hy
            initial begin
                $readmemb($sformatf("%shy_field_%0d.mem", MEM_DIR, k),
                          dut.u_field_store.gen_hy[k].hy_uram_up.uram_block);
                $readmemb($sformatf("%shy_field_%0d.mem", MEM_DIR, k+4),
                          dut.u_field_store.gen_hy[k].hy_uram_bot.uram_block);

                wait(calc_done);

                $writememb($sformatf("%shy_field_result_%0d.mem", MEM_DIR, k),
                           dut.u_field_store.gen_hy[k].hy_uram_up.uram_block);
                $writememb($sformatf("%shy_field_result_%0d.mem", MEM_DIR, k+4),
                           dut.u_field_store.gen_hy[k].hy_uram_bot.uram_block);
            end
        end

        // ---------------- Hx field URAMs: hx_field_0..7 ----------------
        // index 0 and 1 are the standalone "upper" instances
        initial begin
            $readmemb($sformatf("%shx_field_0.mem", MEM_DIR), dut.u_field_store.hx_uram_up_l.uram_block);
            $readmemb($sformatf("%shx_field_1.mem", MEM_DIR), dut.u_field_store.hx_uram_up_r.uram_block);

            wait(calc_done);

            $writememb($sformatf("%shx_field_result_0.mem", MEM_DIR), dut.u_field_store.hx_uram_up_l.uram_block);
            $writememb($sformatf("%shx_field_result_1.mem", MEM_DIR), dut.u_field_store.hx_uram_up_r.uram_block);
        end
        for (k = 2; k < 8; k++) begin : load_hx
            initial begin
                $readmemb($sformatf("%shx_field_%0d.mem", MEM_DIR, k),
                          dut.u_field_store.gen_hx[k].hx_uram.uram_block);

                wait(calc_done);

                $writememb($sformatf("%shx_field_result_%0d.mem", MEM_DIR, k),
                           dut.u_field_store.gen_hx[k].hx_uram.uram_block);
            end
        end

        // ---------------- Constant URAMs: {ez,hy,hx}_coef_0..5 (load only) ----------------
        for (k = 0; k < 6; k++) begin : load_const
            initial begin
                $readmemb($sformatf("%sez_coef_%0d.mem", MEM_DIR, k),
                          dut.u_field_store.gen_const[k].e_const_uram.uram_block);
                $readmemb($sformatf("%shy_coef_%0d.mem", MEM_DIR, k),
                          dut.u_field_store.gen_const[k].hy_const_uram.uram_block);
                $readmemb($sformatf("%shx_coef_%0d.mem", MEM_DIR, k),
                          dut.u_field_store.gen_const[k].hx_const_uram.uram_block);
            end
        end
    endgenerate


    // load pml constants into the LUTRAMs
    generate
        for (genvar a = 0; a < 4; a++) begin : tb_arr
            for (genvar l = 0; l < 4; l++) begin : tb_lane
                initial begin : load_coef
                    logic [35:0] tmp [0:127];
                    $readmemb($sformatf("%spsi_coef.mem", MEM_DIR), tmp);
                    for (int i = 0; i < 8; i++)
                        dut.u_pml_store.g_arr[a].g_lane[l].u_pml_coeff_ram.mem[i] = tmp[{2'(a), 3'(i), 2'(l)}];
                end
            end
        end
    endgenerate
    
    //load source injection stuff in, figured I should probably test the writes a bit anyways
    logic [71:0] src_vals [0:4095];
    logic [71:0] src_mask [0:4095];

    task automatic load_mem(input int sel, input logic [71:0] data [0:4095]);
        for (int a = 0; a < 4096; a++) begin
            @(posedge clk);
            write_package.wr_en <= 1'b1;
            write_package.wr_sel <= sel;
            write_package.wr_addr <= a;
            write_package.wr_data <= data[a];
        end
        @(posedge clk);
        write_package.wr_en <= 1'b0;
    endtask



    initial begin
        
        repeat(50) @(posedge clk);
        
        $readmemb($sformatf("%ssource_values.mem", MEM_DIR), src_vals);
        $readmemb($sformatf("%ssource_mask.mem", MEM_DIR), src_mask);

        load_mem(42, src_vals);
        load_mem(43, src_mask);
        
        repeat(50) @(posedge clk);
        
        // start a new calc
        @(posedge clk);
        start_package.num_steps = NUM_TEST_STEPS;
        start_package.new_calc  = 1'b1;
        start_package.init_calc = 1'b1;
        @(posedge clk);
        start_package.init_calc = 1'b0;
        start_package.new_calc  = 1'b0;

        // wait for busy to actually go high, then for it to drop again
        wait(busy === 1'b1);
        wait(busy === 1'b0);

        // margin to make sure there isn't an issue where memory keeps getting written to
        repeat(10) @(posedge clk);

        calc_done = 1'b1;   // trigger the writemembs
        
        #100; //need to let the wait(calc_done)s trigger

        $finish;
    end

endmodule
