`timescale 1ns / 1ps


// just to quickly test the downsizing module; not rigorous
module downsize_128_to_72_tb;
    
    logic clk = 1'b0;
    logic [127:0] s_tdata;
    logic s_tvalid = 1'b0;
    logic s_tready;

    logic rst;
    logic [71:0] m_tdata;
    logic m_tvalid;
    logic m_tready = 1'b0;
    
    always #5 clk = ~clk;
    
    downsize_128_to_72 dut(.*);
     
    logic [71:0] exp_words [0:63];
    logic [127:0] in_beats [0:35];
    logic [4607:0] bit_stream;
    
    logic [31:0] low_rand;

    initial begin
        for (int i = 0; i < 64; i++) begin
            low_rand = $urandom();
            exp_words[i] = {$urandom(), $urandom(), low_rand[7:0]};
            bit_stream[i*72 +: 72] = exp_words[i];
        end

        for (int i = 0; i < 36; i++) begin
            in_beats[i] = bit_stream[i*128 +: 128];
        end
    end

    
    
    int in_idx = 0;
    int errors = 0;
    int out_idx = 0;

    initial begin
        rst = 1'b1;
        repeat (3) @(posedge clk);
        rst <= 1'b0;

        while (out_idx < 64) begin
            @(posedge clk);

            if (s_tvalid && s_tready)
                in_idx++;

            if (in_idx < 36) begin
                s_tdata  <= in_beats[in_idx];
                s_tvalid <= ($urandom_range(0, 3) != 0);
            end else begin
                s_tdata  <= '0;
                s_tvalid <= 1'b0;
            end

            m_tready <= ($urandom_range(0, 3) != 0);
        end

        repeat (4) @(posedge clk);
        
        if (errors == 0)
            $display("passed");
        else
            $display("%0d errors", errors);

        $finish;
    end

    // Output monitor / scoreboard
    initial begin
        wait(rst == 1'b0);

        forever begin
            @(posedge clk);
            // see if data exited
            if (!rst && m_tvalid && m_tready) begin
                //if data exited, check if it matches expectation
                if (m_tdata !== exp_words[out_idx]) begin
                    errors++;
                end
                out_idx++;
            end
        end
    end   
    
endmodule
