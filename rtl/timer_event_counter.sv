// CE is sampled in the common clock domain. Only edge-history state lives here;
// the architectural counter itself is stored in timer_regfile.
module timer_event_counter (
    input logic clk,
    input logic rst,
    input logic ce,
    input logic prescaler_overflow,
    input logic [47:0] counter,
    input logic [2:0] mode,
    output logic [47:0] counter_next,
    output logic sign_change
);
    logic ce_previous, increment;
    always_ff @(posedge clk or posedge rst) begin
        if (rst) ce_previous <= 1'b0;
        else ce_previous <= ce;
    end
    always_comb begin
        increment = 1'b0;
        case (mode)
            3'd1: increment = prescaler_overflow && ce;
            3'd2: increment = prescaler_overflow && !ce;
            3'd3: increment = ce && !ce_previous;
            3'd4: increment = !ce && ce_previous;
            default: begin end
        endcase
        counter_next = counter + {{47{1'b0}}, increment};
        sign_change = counter[47] ^ counter_next[47];
    end
endmodule
