

//Takes top and bottom Hx inputs, left and right Hy inputs, old Ez input,
//constants Ca and Cb, outputs calculated Ez.
//All field inputs and outputs are 27 bit signed, for this project intended to be 25 fractional bits.
//The constants Ca and Cb are 18 bit signed.
//Keep in mind that the multiplication done here does not handle the absolute minimum edge case,
//if the summed/added H values or E value reach -2 your sim setup will be wrong anyways.
//also your constants probably won't ever be -1, but again even if they do reach that,
//if the other multiplication input reaches -2 you already likely have a problem.
module e_field_compute
    (
    input logic clk,
    input logic signed [26:0] hx_t, hx_b, hy_l, hy_r, ez_old,
    input logic signed [17:0] ca, cb,
    output logic signed [26:0] ez_out
    );
    
    
    //first pipeline stage
    logic signed [26:0] h_diff, ez_old_r;
    logic signed [17:0] ca_r, cb_r;
    
    always_ff @(posedge clk) begin
        h_diff <= hy_l - hy_r - hx_t + hx_b;
        ez_old_r <= ez_old;
        ca_r <= ca;
        cb_r <= cb;
    end
    
    
    //second stage
    logic signed [44:0] h_mult, e_mult;
    logic signed [45:0] he_add; //extra bit for overflow
    
    //assign this addition to keep compiler happy
    assign he_add = h_mult + e_mult + 46'sd32768;
    
    logic tie;
    assign tie = (he_add[15:0] == 16'b0);
    
    always_ff @(posedge clk) begin
        h_mult <= h_diff * cb_r;
        e_mult <= ez_old_r * ca_r;
        
        
        //main version, below is for testing truncation
        ez_out <= {he_add[44], he_add[41:17], he_add[16] & ~tie};
        
        //ez_out <= {he_add_rounded[44], he_add_rounded[41:16]};
    end
    
    //truncation test stuff still.
    //logic signed [45:0] he_add_rounded;
    //assign he_add_rounded = he_add + ((he_add[15] & he_add[44]) ? 46'sd65535 : 46'sd0);
    
endmodule


