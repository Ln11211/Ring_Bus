// 48 timers at 0x00..0x2F. External requester/controller group attaches to
// external_ring_out -> external endpoints -> external_ring_in. All 7 address
// bits are preserved; 0x30..0x3F stays at the top level, never aliases a timer.
module ring_system
    import ring_bus_pkg::*;
#(
    parameter int ENABLE_BIT = 63,
    parameter int STOP_BIT = 62,
    parameter int PULSE_STATE_BIT = 63,
    parameter bit PULSE_LOW_WINS = 1'b1,
    parameter int RESPONSE_DEPTH = 16
)(
    input logic clk, rst,
    input ring_word_t external_ring_in,
    output ring_word_t external_ring_out,
    input logic [47:0] ce,
    output logic [95:0] pulse,
    output logic [47:0] interrupt_outstanding,
    output logic [47:0] response_overflow,
    output logic [47:0] request_rejected,
    output logic [47:0] packet_malformed,
    output logic [14:0] routing_error
);
    ring_word_t top_link [0:3];
    assign top_link[0] = external_ring_in;
    assign external_ring_out = top_link[3];
    for (genvar g = 0; g < 3; g++) begin : groups
        ring_group #(.GROUP_ADDR(7'(16*g)),
            .ENABLE_BIT(ENABLE_BIT), .STOP_BIT(STOP_BIT),
            .PULSE_STATE_BIT(PULSE_STATE_BIT), .PULSE_LOW_WINS(PULSE_LOW_WINS),
            .RESPONSE_DEPTH(RESPONSE_DEPTH)) group_inst (
            .clk(clk), .rst(rst), .upper_ring_in(top_link[g]), .upper_ring_out(top_link[g+1]),
            .ce(ce[16*g +: 16]), .pulse(pulse[32*g +: 32]),
            .interrupt_outstanding(interrupt_outstanding[16*g +: 16]),
            .response_overflow(response_overflow[16*g +: 16]),
            .request_rejected(request_rejected[16*g +: 16]),
            .packet_malformed(packet_malformed[16*g +: 16]),
            .routing_error(routing_error[5*g +: 5])
        );
    end
endmodule
