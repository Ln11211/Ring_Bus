// Pending bits are stored ONLY in regfile register 7. This block owns the
// outstanding-message flag and tracks repeated events during that message.
module timer_interrupts (
    input logic clk,
    input logic rst,
    input logic [3:0] pending,
    input logic [3:0] events,
    input logic sw_write,
    input logic [3:0] sw_value,
    input logic ack_valid,
    input logic [3:0] ack_mask,
    output logic [3:0] pending_next,
    output logic request_valid,
    input logic request_ready,
    output logic [3:0] request_mask,
    output logic outstanding
);
    logic [3:0] repeated, repeated_next;
    logic outstanding_next;
    always_comb begin
        pending_next = pending;
        repeated_next = repeated;
        outstanding_next = outstanding;
        request_valid = !rst && !outstanding && (pending != 0);
        request_mask = pending;

        if (ack_valid && outstanding) begin
            // An acknowledgement must not erase events that happened after
            // the outstanding snapshot, even if they have the same cause bit.
            pending_next = (pending & ~ack_mask) | repeated;
            repeated_next = '0;
            outstanding_next = 1'b0;
        end
        // Explicit policy: a software write replaces the bits after ACK;
        // hardware events set bits last and therefore win simultaneous clears.
        if (sw_write) begin
            pending_next = sw_value;
            repeated_next &= sw_value;
        end
        pending_next |= events;
        if (outstanding && !(ack_valid && outstanding)) begin
            repeated_next |= events;
            if (sw_write) repeated_next |= sw_value;
        end
        if (request_valid && request_ready) begin
            outstanding_next = 1'b1;
            repeated_next = events;
            if (sw_write) repeated_next |= sw_value;
        end
    end
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin outstanding <= 1'b0; repeated <= '0; end
        else begin outstanding <= outstanding_next; repeated <= repeated_next; end
    end
endmodule
