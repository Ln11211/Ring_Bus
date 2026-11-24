module ring_group
    import ring_bus_pkg::*;
#(
    parameter logic [6:0] GROUP_ADDR = 7'h00,
    parameter int ENABLE_BIT = 63,
    parameter int STOP_BIT = 62,
    parameter int PULSE_STATE_BIT = 63,
    parameter bit PULSE_LOW_WINS = 1'b1,
    parameter int RESPONSE_DEPTH = 16
)(
    input logic clk, rst,
    input ring_word_t upper_ring_in,
    output ring_word_t upper_ring_out,
    input logic [15:0] ce,
    output logic [31:0] pulse,
    output logic [15:0] interrupt_outstanding,
    output logic [15:0] response_overflow,
    output logic [15:0] request_rejected,
    output logic [15:0] packet_malformed,
    output logic [4:0] routing_error
);
    ring_word_t group_link [0:4];
    for (genvar b = 0; b < 4; b++) begin : bases
        base_ring #(.BASE_ADDR(GROUP_ADDR + 7'(4*b)),
            .ENABLE_BIT(ENABLE_BIT), .STOP_BIT(STOP_BIT),
            .PULSE_STATE_BIT(PULSE_STATE_BIT), .PULSE_LOW_WINS(PULSE_LOW_WINS),
            .RESPONSE_DEPTH(RESPONSE_DEPTH)) base_inst (
            .clk(clk), .rst(rst), .upper_ring_in(group_link[b]), .upper_ring_out(group_link[b+1]),
            .ce(ce[4*b +: 4]), .pulse(pulse[8*b +: 8]),
            .interrupt_outstanding(interrupt_outstanding[4*b +: 4]),
            .response_overflow(response_overflow[4*b +: 4]),
            .request_rejected(request_rejected[4*b +: 4]),
            .packet_malformed(packet_malformed[4*b +: 4]), .routing_error(routing_error[b])
        );
    end
    ring_router #(.REGION_ADDR(GROUP_ADDR), .REGION_MASK(7'h70)) router (
        .clk(clk), .rst(rst), .lower_ring_in(group_link[4]), .lower_ring_out(group_link[0]),
        .upper_ring_in(upper_ring_in), .upper_ring_out(upper_ring_out),
        .routing_error(routing_error[4])
    );
endmodule
