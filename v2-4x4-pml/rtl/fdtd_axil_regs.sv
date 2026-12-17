`timescale 1ns / 1ps

// AXI4-Lite slave register block. Runs on the CORE clock (the interconnect/SmartConnect in the
// block design does the clock crossing from the PS clock, so nothing in here needs a CDC).
// Handles one transaction at a time, which is plenty for a control interface.
//
// Register map (32-bit registers, byte addresses):
//   0x00 CTRL      W   write-1 pulses (one cycle each): [0] start sim  [1] start read  [2] reset writes  [3] reset reads
//   0x04 NUM_STEPS R/W [19:0] number of time steps for the next sim
//   0x08 SIM_FLAGS R/W [0] new_calc (1 = fresh sim, clears psi; 0 = resume)
//                      [4:1] source_recur (one bit per source, 1 = that source repeats)
//   0x0C STATUS    R   [0] busy  [1] write_done  [2] read_idle
//   0x10 PSI_A     R/W [17:0] PML 'a' coefficient (signed)
//   0x14 PSI_B     R/W [17:0] PML 'b' coefficient (signed)
//   0x18 PSI_CMD   R/W [2:0] idx  [4:3] array (0 EZ_X, 1 EZ_Y, 2 HX, 3 HY)  [6:5] lane
//                      writing this register stores {PSI_A, PSI_B} into that entry
//   0x1C ID        R   constant 0xFD7D0001, read it first to check the bus works
module fdtd_axil_regs import fdtd_pkg::*;
    (
    input  logic clk,
    input  logic aresetn,

    input  logic [4:0]  s_axi_awaddr,
    input  logic        s_axi_awvalid,
    output logic        s_axi_awready,
    input  logic [31:0] s_axi_wdata,
    input  logic [3:0]  s_axi_wstrb,
    input  logic        s_axi_wvalid,
    output logic        s_axi_wready,
    output logic [1:0]  s_axi_bresp,
    output logic        s_axi_bvalid,
    input  logic        s_axi_bready,
    input  logic [4:0]  s_axi_araddr,
    input  logic        s_axi_arvalid,
    output logic        s_axi_arready,
    output logic [31:0] s_axi_rdata,
    output logic [1:0]  s_axi_rresp,
    output logic        s_axi_rvalid,
    input  logic        s_axi_rready,

    // to the design
    output start_t       start_package,
    output psi_coef_wr_t psi_const_write,
    output logic         rst_writes,
    output logic         start_read,
    output logic         rst_reads,

    // from the design
    input  logic busy, write_done, read_idle
    );

    assign s_axi_bresp = 2'b00;   // always OKAY
    assign s_axi_rresp = 2'b00;

    // ---------------- write channel ----------------
    logic        aw_got = 0, w_got = 0;
    logic [4:0]  awaddr_q;
    logic [31:0] wdata_q;

    assign s_axi_awready = !aw_got && !s_axi_bvalid;
    assign s_axi_wready  = !w_got  && !s_axi_bvalid;

    logic [NUM_STEPS_W-1:0] num_steps_r = '0;
    logic                   new_calc_r  = 1'b0;
    logic [3:0]             source_recur_r = '0;
    logic [COEF_W-1:0]      psi_a_r = '0, psi_b_r = '0;
    logic [6:0]             psi_cmd_r = '0;
    logic                   init_pulse = 0, psi_wr_pulse = 0;

    assign start_package = '{init_calc: init_pulse, num_steps: num_steps_r, new_calc: new_calc_r, source_recur: source_recur_r};
    assign psi_const_write = '{data:      '{a: psi_a_r, b: psi_b_r},
                               idx:       psi_cmd_r[2:0],
                               array_sel: coef_array_t'(psi_cmd_r[4:3]),
                               lane_sel:  psi_cmd_r[6:5],
                               wr_en:     psi_wr_pulse};

    always_ff @(posedge clk) begin
        // pulses default to 0 every cycle
        init_pulse   <= 1'b0;
        psi_wr_pulse <= 1'b0;
        rst_writes   <= 1'b0;
        start_read   <= 1'b0;
        rst_reads    <= 1'b0;

        if (s_axi_awvalid && s_axi_awready) begin aw_got <= 1'b1; awaddr_q <= s_axi_awaddr; end
        if (s_axi_wvalid  && s_axi_wready)  begin w_got  <= 1'b1; wdata_q  <= s_axi_wdata;  end

        if (aw_got && w_got && !s_axi_bvalid) begin
            aw_got       <= 1'b0;
            w_got        <= 1'b0;
            s_axi_bvalid <= 1'b1;
            case (awaddr_q[4:2])
                3'd0: begin
                    init_pulse <= wdata_q[0];
                    start_read <= wdata_q[1];
                    rst_writes <= wdata_q[2];
                    rst_reads  <= wdata_q[3];
                end
                3'd1: num_steps_r <= wdata_q[NUM_STEPS_W-1:0];
                3'd2: begin
                    new_calc_r     <= wdata_q[0];
                    source_recur_r <= wdata_q[4:1];
                end
                3'd4: psi_a_r     <= wdata_q[COEF_W-1:0];
                3'd5: psi_b_r     <= wdata_q[COEF_W-1:0];
                3'd6: begin
                    psi_cmd_r    <= wdata_q[6:0];
                    psi_wr_pulse <= 1'b1;
                end
                default: ;   // STATUS, ID, unused: writes ignored
            endcase
        end
        if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 1'b0;

        if (!aresetn) begin
            aw_got <= 0; w_got <= 0; s_axi_bvalid <= 0;
            init_pulse <= 0; psi_wr_pulse <= 0; rst_writes <= 0; start_read <= 0; rst_reads <= 0;
        end
    end

    // ---------------- read channel ----------------
    assign s_axi_arready = !s_axi_rvalid;

    always_ff @(posedge clk) begin
        if (s_axi_arvalid && s_axi_arready) begin
            s_axi_rvalid <= 1'b1;
            case (s_axi_araddr[4:2])
                3'd0:    s_axi_rdata <= 32'd0;
                3'd1:    s_axi_rdata <= 32'(num_steps_r);
                3'd2:    s_axi_rdata <= {27'd0, source_recur_r, new_calc_r};
                3'd3:    s_axi_rdata <= {29'd0, read_idle, write_done, busy};
                3'd4:    s_axi_rdata <= 32'(psi_a_r);
                3'd5:    s_axi_rdata <= 32'(psi_b_r);
                3'd6:    s_axi_rdata <= 32'(psi_cmd_r);
                default: s_axi_rdata <= 32'hFD7D0001;
            endcase
        end
        if (s_axi_rvalid && s_axi_rready) s_axi_rvalid <= 1'b0;
        if (!aresetn) s_axi_rvalid <= 1'b0;
    end
endmodule