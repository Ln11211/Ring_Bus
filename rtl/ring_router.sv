`ifndef RING_ROUTER_SV
`define RING_ROUTER_SV
// Two registered ring ports, one clock per hop. Packet routing is decided at
// Start and held through End. No packet copies or store-and-forward buffers.
module ring_router
    import ring_bus_pkg::*;
#(
    parameter logic [6:0] REGION_ADDR = 7'h00,
    parameter logic [6:0] REGION_MASK = 7'h7C,
    parameter bit USE_RUNTIME_REGION_ADDR = 1'b0
)(
    input logic clk,
    input logic rst,
    input logic [6:0] runtime_region_addr,
    input ring_word_t lower_ring_in,
    output ring_word_t lower_ring_out,
    input ring_word_t upper_ring_in,
    output ring_word_t upper_ring_out,
    output logic routing_error
);
    logic lower_up, upper_down;
    logic lower_up_next, upper_down_next;
    logic route_lower_up, route_upper_down;
    logic lower_present, upper_present;
    logic lower_claim, upper_claim, conflict;
    logic held_lower_token, held_upper_token;
    logic held_lower_next, held_upper_next;
    ring_word_t lower_next, upper_next;
    logic [6:0] local_region_addr;
    assign local_region_addr = USE_RUNTIME_REGION_ADDR ? runtime_region_addr : REGION_ADDR;

    always_comb begin
        lower_up_next = lower_up;
        upper_down_next = upper_down;
        route_lower_up = lower_up;
        route_upper_down = upper_down;
        if (lower_ring_in.ctrl == CTRL_START) begin
            route_lower_up = ((lower_ring_in.data[6:0] & REGION_MASK) !=
                              (local_region_addr & REGION_MASK));
            lower_up_next = route_lower_up;
        end else if (lower_ring_in.ctrl == CTRL_IDLE) begin
            // Token returning from the lower subtree continues on the parent.
            route_lower_up = 1'b1;
            lower_up_next = 1'b0;
        end else if (lower_ring_in.ctrl == CTRL_END) lower_up_next = 1'b0;

        if (upper_ring_in.ctrl == CTRL_START) begin
            route_upper_down = ((upper_ring_in.data[6:0] & REGION_MASK) ==
                                (local_region_addr & REGION_MASK));
            upper_down_next = route_upper_down;
        end else if (upper_ring_in.ctrl == CTRL_IDLE) begin
            // A token arriving from the parent visits this entire subtree.
            route_upper_down = 1'b1;
            upper_down_next = 1'b0;
        end else if (upper_ring_in.ctrl == CTRL_END) upper_down_next = 1'b0;

        lower_present = lower_ring_in.ctrl != CTRL_IDLE || lower_ring_in.data[7];
        upper_present = upper_ring_in.ctrl != CTRL_IDLE || upper_ring_in.data[7];
        lower_next = '{ctrl: CTRL_IDLE, data: 8'h00};
        upper_next = '{ctrl: CTRL_IDLE, data: 8'h00};
        lower_claim = 1'b0;
        upper_claim = 1'b0;
        conflict = 1'b0;
        held_lower_next = held_lower_token;
        held_upper_next = held_upper_token;
        if (lower_present) begin
            if (route_lower_up) begin
                upper_next = lower_ring_in;
                upper_claim = 1'b1;
            end else begin
                lower_next = lower_ring_in;
                lower_claim = 1'b1;
            end
        end
        if (upper_present) begin
            if (route_upper_down) begin
                if (lower_claim) begin
                    if (lower_next.ctrl == CTRL_IDLE && lower_next.data[7] &&
                        upper_ring_in.ctrl == CTRL_START) begin
                        // Merge a returning idle token into the competing
                        // packet's Start; a token-bearing Start already has it.
                        lower_next = upper_ring_in;
                        lower_next.data[7] = 1'b1;
                    end else if (upper_ring_in.ctrl == CTRL_IDLE && upper_ring_in.data[7])
                        held_lower_next = 1'b1;
                    else conflict = 1'b1;
                end
                else lower_next = upper_ring_in;
            end else begin
                if (upper_claim) begin
                    if (upper_next.ctrl == CTRL_IDLE && upper_next.data[7] &&
                        upper_ring_in.ctrl != CTRL_IDLE) begin
                        // A packet already in flight owns this output. Keep
                        // the returning token until the packet has passed.
                        upper_next = upper_ring_in;
                        if (upper_ring_in.ctrl == CTRL_START)
                            upper_next.data[7] = 1'b1;
                        else
                            held_upper_next = 1'b1;
                    end else if (upper_ring_in.ctrl == CTRL_IDLE && upper_ring_in.data[7])
                        held_upper_next = 1'b1;
                    else conflict = 1'b1;
                end
                else upper_next = upper_ring_in;
            end
        end
        // If the lower input's idle token lost to a packet, the packet must
        // win the shared output. Reuse its Start token rather than duplicating.
        if (lower_present && lower_ring_in.ctrl == CTRL_IDLE && lower_ring_in.data[7] &&
            upper_present && upper_ring_in.ctrl != CTRL_IDLE &&
            !route_upper_down && route_lower_up) begin
            upper_next = upper_ring_in;
            if (upper_ring_in.ctrl == CTRL_START)
                upper_next.data[7] = 1'b1;
            else
                held_upper_next = 1'b1;
            conflict = 1'b0;
        end
        if (held_lower_token && lower_next.ctrl == CTRL_IDLE && !lower_next.data[7]) begin
            lower_next.data[7] = 1'b1;
            held_lower_next = 1'b0;
        end
        if (held_upper_token && upper_next.ctrl == CTRL_IDLE && !upper_next.data[7]) begin
            upper_next.data[7] = 1'b1;
            held_upper_next = 1'b0;
        end
        if (lower_next.ctrl == CTRL_IDLE) lower_next.data[6:0] = '0;
        if (upper_next.ctrl == CTRL_IDLE) upper_next.data[6:0] = '0;
    end
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            lower_up <= 1'b0; upper_down <= 1'b0;
            held_lower_token <= 1'b0; held_upper_token <= 1'b0;
            lower_ring_out <= '{ctrl: CTRL_IDLE, data: 8'h00};
            upper_ring_out <= '{ctrl: CTRL_IDLE, data: 8'h00};
            routing_error <= 1'b0;
        end else begin
            lower_up <= lower_up_next; upper_down <= upper_down_next;
            held_lower_token <= held_lower_next;
            held_upper_token <= held_upper_next;
            lower_ring_out <= lower_next; upper_ring_out <= upper_next;
            // A collision signals an invalid traffic/token invariant. There is
            // no backpressure on a ring link; the system must never cause this.
            if (conflict) routing_error <= 1'b1;
        end
    end
endmodule
`endif
