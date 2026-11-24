module base_ring
    import ring_bus_pkg::*;
#(
    parameter logic [6:0] BASE_ADDR = 7'h00,
    parameter int ENABLE_BIT = 63,
    parameter int STOP_BIT = 62,
    parameter int PULSE_STATE_BIT = 63,
    parameter bit PULSE_LOW_WINS = 1'b1,
    parameter int RESPONSE_DEPTH = 16
)(
    input logic clk, rst,
    input ring_word_t upper_ring_in,
    output ring_word_t upper_ring_out,
    input logic [3:0] ce,
    output logic [7:0] pulse,
    output logic [3:0] interrupt_outstanding,
    output logic [3:0] response_overflow,
    output logic [3:0] request_rejected,
    output logic [3:0] packet_malformed,
    output logic routing_error
);
    ring_word_t local_link [0:4];
    for (genvar t = 0; t < 4; t++) begin : timers
        timer_device #(.DEVICE_ADDR(BASE_ADDR + 7'(t)),
            .ENABLE_BIT(ENABLE_BIT), .STOP_BIT(STOP_BIT),
            .PULSE_STATE_BIT(PULSE_STATE_BIT), .PULSE_LOW_WINS(PULSE_LOW_WINS),
            .RESPONSE_DEPTH(RESPONSE_DEPTH)) device (
            .clk(clk), .rst(rst), .ring_in(local_link[t]), .ring_out(local_link[t+1]),
            .ce(ce[t]), .pulse(pulse[2*t +: 2]), .interrupt_pending(),
            .interrupt_outstanding(interrupt_outstanding[t]),
            .response_overflow(response_overflow[t]), .request_rejected(request_rejected[t]),
            .packet_malformed(packet_malformed[t])
        );
    end
    ring_router #(.REGION_ADDR(BASE_ADDR), .REGION_MASK(7'h7C)) router (
        .clk(clk), .rst(rst), .lower_ring_in(local_link[4]), .lower_ring_out(local_link[0]),
        .upper_ring_in(upper_ring_in), .upper_ring_out(upper_ring_out),
        .routing_error(routing_error)
    );
endmodule
