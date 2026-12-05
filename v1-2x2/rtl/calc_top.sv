`timescale 1ns / 1ps


//"top" module for the calculation passes (Yes I changed this name for the next version, vivado is just annoying
//for renaming stuff so it's being left as this).
//Handles most aspects of the calculation cycle, handles the decision making for who controls reads and writes.
//Way too much stuff happening in this module, in next version the equivalent will be much cleaner with submodules
//handling these functions.
//Using left handed coordinate system, y increases downwards, x increases rightwards, z increases out of the page.
//Field and constants are fixed point signed with 1 integer bit, keep in mind for calculations between them.
//Standard format for the 72 bit data will be 53:27 is the left or upper value, 26:0 is the right or bottom value,
//18 bit constant takes the most significant bits if used.
//IMPORTANT: Ca and Cb for boundary H values should be 0 (which is default for URAM), but make sure no nonzero values
//are loaded in for them, particularly for the top Hx boundary.
module calc_top(
    input logic clk,
    input logic init_calc,
    input logic ezl_ext_en, ezr_ext_en, hyl_ext_en, hyr_ext_en, hxu_ext_en, hxb_ext_en,
                ecl_w_en, ecr_w_en, hcl_w_en, hcr_w_en, hcu_w_en, hcb_w_en,
    input logic [71:0] write_data,
    input logic [13:0] ext_r_addr, ext_w_addr,
    input logic [19:0] num_steps,
    input logic [3:0] uram_r_sel,   
    output logic busy,
    output logic [71:0] read_data
    );
    
    
    
    //define input values
    //naming convention for these values: <calculation type>_<data type>_<relative location>
    //u = upper, b = bottom, m = middle, l = left, r = right
    logic [26:0]    e_hx_ul, e_hx_ur, e_hx_ml, e_hx_mr, e_hx_bl, e_hx_br,
                    e_hy_ul, e_hy_um, e_hy_ur, e_hy_bl, e_hy_bm, e_hy_br,
                    e_ez_ul, e_ez_ur, e_ez_bl, e_ez_br;
    logic [26:0]    h_ez_um, h_ez_ur, h_ez_ml, h_ez_mm, h_ez_mr, h_ez_bl, h_ez_bm, h_ez_br,
                    h_hy_ul, h_hy_ur, h_hy_bl, h_hy_br,
                    h_hx_ul, h_hx_ur, h_hx_bl, h_hx_br;
    logic [17:0]    ez_ca_ul, ez_cb_ul, ez_ca_ur, ez_cb_ur, ez_ca_bl, ez_cb_bl, ez_ca_br, ez_cb_br,
                    hy_ca_ul, hy_cb_ul, hy_ca_ur, hy_cb_ur, hy_ca_bl, hy_cb_bl, hy_ca_br, hy_cb_br,
                    hx_ca_ul, hx_cb_ul, hx_ca_ur, hx_cb_ur, hx_ca_bl, hx_cb_bl, hx_ca_br, hx_cb_br;
                    
    
    //define calculation output values
    logic [26:0]    ez_ul_result, ez_ur_result, ez_bl_result, ez_br_result,
                    hy_ul_result, hy_ur_result, hy_bl_result, hy_br_result,
                    hx_ul_result, hx_ur_result, hx_bl_result, hx_br_result;
                    
                    
    //define write values
    logic [71:0] ez_left_in, ez_right_in, hx_up_in, hx_bot_in, hy_left_in, hy_right_in;
    
    //define read and write addresses
    logic [13:0]    //ez_up_w_addr, ez_bot_w_addr, ez_up_r_addr, ez_bot_r_addr,
                    //hx_up_w_addr, hx_bot_w_addr, hx_up_r_addr, hx_bot_r_addr,
                    //hy_left_w_addr, hy_right_w_addr, hy_left_r_addr, hy_right_r_addr,
                    w_addr, r_addr, hxu_r_addr, hyl_r_addr;
    
    //define read asynch outputs
    logic [71:0] hx_up_out, hx_bot_out, hy_left_out, hy_right_out, ez_left_out, ez_right_out,
                 hc_up_out, hc_bot_out, hc_left_out, hc_right_out, ec_left_out, ec_right_out;
                 
    //define write enables entering the URAM
    logic hyl_w_en, hyr_w_en, ezl_w_en, ezr_w_en, hxu_w_en, hxb_w_en;
    
    // instantiate URAM blocks for field values
    uram2x2 ez_field_left (
        .clk    (clk),
        .w_en   (ezl_w_en), 
        .wr_data(ez_left_in),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (ez_left_out)
    );

    uram2x2 ez_field_right (
        .clk    (clk),
        .w_en   (ezr_w_en),
        .wr_data(ez_right_in),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (ez_right_out)
    );
    
    //during E cycle, needs to be 1 index ahead
    uram2x2 hy_field_left (
        .clk    (clk),
        .w_en   (hyl_w_en),
        .wr_data(hy_left_in),
        .w_addr (w_addr),
        .r_addr (hyl_r_addr), 
        .r_data (hy_left_out)
    );

    uram2x2 hy_field_right (
        .clk    (clk),
        .w_en   (hyr_w_en),
        .wr_data(hy_right_in),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (hy_right_out)
    );
    
    // here "up" refers to rows 0, 2, 4, etc. "bot" is 1, 3, 5 etc.
    // but in reality the higher row pulled in will be flipped for E calcs, so need a separate address for "top"
    // the logic for this will be handled by the calc_control module.
    uram2x2 hx_field_up (
        .clk    (clk),
        .w_en   (hxu_w_en),
        .wr_data(hx_up_in),
        .w_addr (w_addr),
        .r_addr (hxu_r_addr),
        .r_data (hx_up_out)
    );

    uram2x2 hx_field_bot (
        .clk    (clk),
        .w_en   (hxb_w_en),
        .wr_data(hx_bot_in),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (hx_bot_out)
    );
    
    // instantiate URAM blocks for constants, currently just going to put them all in these blocks
    // format for data is {Ca up/left, Cb up/left, Ca bot/right, Cb bot/right}
    uram2x2 ez_const_left (
        .clk    (clk),
        .w_en   (ecl_w_en),
        .wr_data(write_data),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (ec_left_out)
    );

    uram2x2 ez_const_right (
        .clk    (clk),
        .w_en   (ecr_w_en),
        .wr_data(write_data),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (ec_right_out)
    );
    
    uram2x2 hy_const_left (
        .clk    (clk),
        .w_en   (hcl_w_en),
        .wr_data(write_data),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (hc_left_out)
    );

    uram2x2 hy_const_right (
        .clk    (clk),
        .w_en   (hcr_w_en),
        .wr_data(write_data),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (hc_right_out)
    );
    
    uram2x2 hx_const_up (
        .clk    (clk),
        .w_en   (hcu_w_en),
        .wr_data(write_data),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (hc_up_out)
    );

    uram2x2 hx_const_bot (
        .clk    (clk),
        .w_en   (hcb_w_en),
        .wr_data(write_data),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .r_data (hc_bot_out)
    );
    
    //register constant input signals despite already being registered out of URAM modules in order to
    //keep them aligned with the field inputs that are held an extra cycle.
    always_ff @(posedge clk) begin
        {ez_ca_ul, ez_cb_ul, ez_ca_bl, ez_cb_bl}
        <= {ec_left_out[71:54], ec_left_out[53:36], ec_left_out[35:18], ec_left_out[17:0]};
        {ez_ca_ur, ez_cb_ur, ez_ca_br, ez_cb_br}
        <= {ec_right_out[71:54], ec_right_out[53:36], ec_right_out[35:18], ec_right_out[17:0]};
        
        {hy_ca_ul, hy_cb_ul, hy_ca_bl, hy_cb_bl}
        <= {hc_left_out[71:54], hc_left_out[53:36], hc_left_out[35:18], hc_left_out[17:0]};
        {hy_ca_ur, hy_cb_ur, hy_ca_br, hy_cb_br}
        <= {hc_right_out[71:54], hc_right_out[53:36], hc_right_out[35:18], hc_right_out[17:0]};
        
        {hx_ca_ul, hx_cb_ul, hx_ca_ur, hx_cb_ur}
        <= {hc_up_out[71:54], hc_up_out[53:36], hc_up_out[35:18], hc_up_out[17:0]};
        {hx_ca_bl, hx_cb_bl, hx_ca_br, hx_cb_br}
        <= {hc_bot_out[71:54], hc_bot_out[53:36], hc_bot_out[35:18], hc_bot_out[17:0]};
    end 
    
    //data overlapping/holding stuff:
    
    //srl length 128 is correct given that you load the top values for current 2x2 1 cycle after it is loaded into the
    //initial registers in this module to be sent to the compute modules
    
    //actually, the ez_row (used for H calculations) remains the default 128 long, 
    logic [53:0] hx_srl_out, hx_srl_in, ez_srl_in, ez_srl_out;
    
    srl_54_row #(.LENGTH(127)) hx_row
    (
        .clk    (clk),
        .in     (hx_srl_in),
        .out    (hx_srl_out)
    );
    
    srl_54_row ez_row (
        .clk    (clk),
        .in     (ez_srl_in),
        .out    (ez_srl_out)
    );
    
    
    //handle what value to enter into SRLs and where to send them:
    logic first_row_ez; //equals 1 if currently needs Hx values for first row of Ez calcs, they should be zeros.
    always_ff @(posedge clk) begin
        if(first_row_ez == 1) begin
            e_hx_ul <= 27'b0;
            e_hx_ur <= 27'b0;
        end
        else begin
            e_hx_ul <= hx_srl_out[53:27];
            e_hx_ur <= hx_srl_out[26:0]; 
        end
    end
    
    assign {h_ez_um, h_ez_ur} = ez_srl_out;
    
    //store current 2x2 bottom values for use in top of next row of 2x2s
    assign hx_srl_in = {e_hx_bl, e_hx_br};
    assign ez_srl_in = {h_ez_bm, h_ez_br};
    
    //index 2 will be the old value for both (left end), then 1, 0 goes middle to right in that order
    logic [53:0] ez_reg [2:0]; //used for H calculations
    logic [53:0] hy_reg [2:0]; //used for E calculations
    
    //logic for grabbing zeros for first Hy leftmost values in Ez calc phase
    logic first_cell_ez;
    
    always_ff @(posedge clk) begin
        ez_reg[2] <= ez_reg[0];
        hy_reg[2] <= first_cell_ez ? 54'b0 : hy_reg[0]; //need to be zeros specifically for first cell of Ez
        
        ez_reg[1] <= ez_left_out[53:0];
        ez_reg[0] <= ez_right_out[53:0];
        
        //when during E calc cycle, should be the middle and right column of Hy within the 2x2 cell,
        //when during H calc cycle, should be the left and middle column. 
        hy_reg[1] <= hy_right_out[53:0];
        hy_reg[0] <= hy_left_out[53:0];
        
    end
    
    //connect h calc inputs to the above registers
    assign {h_hy_ul, h_hy_bl} = hy_reg[0]; 
    assign {h_hy_ur, h_hy_br} = hy_reg[1];
    assign {h_ez_ml, h_ez_bl} = ez_reg[2]; 
    assign {h_ez_mm, h_ez_bm} = ez_reg[1];
    assign {h_ez_mr, h_ez_br} = ez_reg[0];
    
    //connect e calc inputs to the above registers
    assign {e_hy_ul, e_hy_bl} = hy_reg[2]; 
    assign {e_hy_um, e_hy_bm} = hy_reg[1];
    assign {e_hy_ur, e_hy_br} = hy_reg[0];
    assign {e_ez_ul, e_ez_bl} = ez_reg[1]; 
    assign {e_ez_ur, e_ez_br} = ez_reg[0];
    
    //register input values that aren't already accounted for by the row LSR or the bove registers (should just be hx values?)
    logic [53:0] hx_up_out_r, hx_bot_out_r;
    always_ff @(posedge clk) begin
        hx_up_out_r <= hx_up_out[53:0];
        hx_bot_out_r <= hx_bot_out[53:0];
    end
    
    //connect h calc inputs again
    assign {h_hx_ul, h_hx_ur} = hx_up_out_r;
    assign {h_hx_bl, h_hx_br} = hx_bot_out_r;
    
    //connect e calc inputs again
    //these seem flipped because the "up" hx URAM block is actually feeding in the bottom row of the 2x2
    assign {e_hx_ml, e_hx_mr} = hx_bot_out_r;
    assign {e_hx_bl, e_hx_br} = hx_up_out_r;
    
    
    
    //instantiate compute modules:
        
    // first E input is the left cell, second E input is the right cell
    h_field_compute hy_compute_ul (
        .clk   (clk),
        .e_1   (h_ez_mm),
        .e_2   (h_ez_ml),
        .h_old (h_hy_ul),
        .ca    (hy_ca_ul),
        .cb    (hy_cb_ul),
        .h_out (hy_ul_result)
    );

    h_field_compute hy_compute_ur (
        .clk   (clk),
        .e_1   (h_ez_mr),
        .e_2   (h_ez_mm),
        .h_old (h_hy_ur),
        .ca    (hy_ca_ur),
        .cb    (hy_cb_ur),
        .h_out (hy_ur_result)
    );

    h_field_compute hy_compute_bl (
        .clk   (clk),
        .e_1   (h_ez_bm),
        .e_2   (h_ez_bl),
        .h_old (h_hy_bl),
        .ca    (hy_ca_bl),
        .cb    (hy_cb_bl),
        .h_out (hy_bl_result)
    );

    h_field_compute hy_compute_br (
        .clk   (clk),
        .e_1   (h_ez_br),
        .e_2   (h_ez_bm),
        .h_old (h_hy_br),
        .ca    (hy_ca_br),
        .cb    (hy_cb_br),
        .h_out (hy_br_result)
    );
    
    // first E input is bottom cell, second E input is upper cell
    h_field_compute hx_compute_ul (
        .clk   (clk),
        .e_1   (h_ez_um),
        .e_2   (h_ez_mm),
        .h_old (h_hx_ul),
        .ca    (hx_ca_ul),
        .cb    (hx_cb_ul),
        .h_out (hx_ul_result)
    );

    h_field_compute hx_compute_ur (
        .clk   (clk),
        .e_1   (h_ez_ur),
        .e_2   (h_ez_mr),
        .h_old (h_hx_ur),
        .ca    (hx_ca_ur),
        .cb    (hx_cb_ur),
        .h_out (hx_ur_result)
    );

    h_field_compute hx_compute_bl (
        .clk   (clk),
        .e_1   (h_ez_mm),
        .e_2   (h_ez_bm),
        .h_old (h_hx_bl),
        .ca    (hx_ca_bl),
        .cb    (hx_cb_bl),
        .h_out (hx_bl_result)
    );

    h_field_compute hx_compute_br (
        .clk   (clk),
        .e_1   (h_ez_mr),
        .e_2   (h_ez_br),
        .h_old (h_hx_br),
        .ca    (hx_ca_br),
        .cb    (hx_cb_br),
        .h_out (hx_br_result)
    );
    
    // first hx input is top, second bottom, first hy input is left, second right
    e_field_compute e_compute_ul (
        .clk    (clk),
        .hx_t   (e_hx_ul),
        .hx_b   (e_hx_ml),
        .hy_l   (e_hy_ul),
        .hy_r   (e_hy_um),
        .ez_old (e_ez_ul),
        .ca     (ez_ca_ul),
        .cb     (ez_cb_ul),
        .ez_out (ez_ul_result)
    );

    e_field_compute e_compute_ur (
        .clk    (clk),
        .hx_t   (e_hx_ur),
        .hx_b   (e_hx_mr),
        .hy_l   (e_hy_um),
        .hy_r   (e_hy_ur),
        .ez_old (e_ez_ur),
        .ca     (ez_ca_ur),
        .cb     (ez_cb_ur),
        .ez_out (ez_ur_result)
    );

    e_field_compute e_compute_bl (
        .clk    (clk),
        .hx_t   (e_hx_ml),
        .hx_b   (e_hx_bl),
        .hy_l   (e_hy_bl),
        .hy_r   (e_hy_bm),
        .ez_old (e_ez_bl),
        .ca     (ez_ca_bl),
        .cb     (ez_cb_bl),
        .ez_out (ez_bl_result)
    );

    e_field_compute e_compute_br (
        .clk    (clk),
        .hx_t   (e_hx_mr),
        .hx_b   (e_hx_br),
        .hy_l   (e_hy_bm),
        .hy_r   (e_hy_br),
        .ez_old (e_ez_br),
        .ca     (ez_ca_br),
        .cb     (ez_cb_br),
        .ez_out (ez_br_result)
    );
    
    
    //merge results back together for URAM inputs
    logic [71:0] hy_left_result, hy_right_result, ez_left_result, ez_right_result, hx_up_result, hx_bot_result;
    
    assign hy_left_result = {18'b0, hy_ul_result, hy_bl_result};
    assign hy_right_result = {18'b0, hy_ur_result, hy_br_result};
    assign ez_left_result = {18'b0, ez_ul_result, ez_bl_result};
    assign ez_right_result = {18'b0, ez_ur_result, ez_br_result};
    assign hx_up_result = {18'b0, hx_ul_result, hx_ur_result};
    assign hx_bot_result = {18'b0, hx_bl_result, hx_br_result};
    
    
    //instantiate addressing module
    logic [13:0] calc_r_addr, hx_up_r_addr, calc_w_addr, hy_left_r_addr;
    logic h_w_en, e_w_en;
        
        
    //4 cycles latency from URAM modules, 1 from staging after, 2 from calc modules, so 7 total.
    //EDIT: ACTUALLY CALC HAS 3 STAGES, SO 8 TOTAL.
    calc_control #(.PIPELINE_LATENCY(8)) calc_cycle_controller (
        .*
    );
    
    always_comb begin
        if(busy == 1) begin
            r_addr = calc_r_addr;
            hxu_r_addr = hx_up_r_addr;
            hyl_r_addr = hy_left_r_addr;
            w_addr = calc_w_addr;
            
            hyl_w_en = h_w_en;
            hyr_w_en = h_w_en;
            ezl_w_en = e_w_en;
            ezr_w_en = e_w_en;
            hxu_w_en = h_w_en;
            hxb_w_en = h_w_en;
            
            ez_left_in = ez_left_result;
            ez_right_in = ez_right_result;
            hy_left_in = hy_left_result;
            hy_right_in = hy_right_result;
            hx_up_in = hx_up_result;
            hx_bot_in = hx_bot_result;
        end
        else begin
            r_addr = ext_r_addr;
            hxu_r_addr = ext_r_addr;
            hyl_r_addr = ext_r_addr;
            w_addr = ext_w_addr;
            
            hyl_w_en = hyl_ext_en;
            hyr_w_en = hyr_ext_en;
            ezl_w_en = ezl_ext_en;
            ezr_w_en = ezr_ext_en;
            hxu_w_en = hxu_ext_en;
            hxb_w_en = hxb_ext_en;
            
            ez_left_in = write_data;
            ez_right_in = write_data;
            hy_left_in = write_data;
            hy_right_in = write_data;
            hx_up_in = write_data;
            hx_bot_in = write_data;
        end
        
    end
    
    //read selection
    always_ff @(posedge clk) begin
        case(uram_r_sel)
            4'd0:   read_data <= ez_left_out;
            4'd1:   read_data <= ez_right_out;
            4'd2:   read_data <= hy_left_out;
            4'd3:   read_data <= hy_right_out;
            4'd4:   read_data <= hx_up_out;
            4'd5:   read_data <= hx_bot_out;
            default: read_data <= read_data;
        endcase        
    end
    
endmodule
