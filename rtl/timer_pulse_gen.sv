// V1.2 range rule: pulse is high when high_threshold >= accumulator
// and low_threshold < accumulator. Inputs are 49 bits, accumulator is 48.
// The high state bit and threshold-disable encoding remain configurable at
// timer_device level pending instructor clarification.
module timer_pulse_gen #(
    parameter bit LOW_WINS = 1'b1
)(
    input logic [47:0] accumulator,
    input logic [48:0] high_threshold,
    input logic [48:0] low_threshold,
    input logic pulse_state,
    output logic pulse_next,
    output logic rise_event
);
    always_comb begin
        pulse_next = (high_threshold >= {1'b0, accumulator}) &&
                     (low_threshold < {1'b0, accumulator});
        rise_event = !pulse_state && pulse_next;
    end
endmodule
