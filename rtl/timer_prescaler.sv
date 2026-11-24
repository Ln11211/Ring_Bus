// State lives in timer_regfile; this block computes one clock's arithmetic.
module timer_prescaler (
    input logic [47:0] accumulator,
    input logic [47:0] phase_increment,
    input logic enable,
    input logic stop_on_overflow,
    output logic [47:0] accumulator_next,
    output logic enable_next,
    output logic overflow
);
    logic [48:0] sum;
    always_comb begin
        sum = {1'b0, accumulator} + {1'b0, phase_increment};
        accumulator_next = accumulator;
        enable_next = enable;
        overflow = 1'b0;
        if (enable) begin
            accumulator_next = sum[47:0];
            overflow = sum[48];
            if (sum[48] && stop_on_overflow) enable_next = 1'b0;
        end
    end
endmodule
