// Command adapter between ring_node and timer_regfile. Local packet_complete
// qualifies the RX fields; no register operation occurs on partial packets.
module timer_bus_adapter
    import ring_bus_pkg::*;
#(
    parameter int RESPONSE_DEPTH = 16  // Must be >= 1; covers 15 requester sources.
)(
    input logic clk,
    input logic rst,
    input logic packet_complete,
    input logic packet_malformed,
    input logic [6:0] packet_src,
    input logic [2:0] packet_cmd,
    input logic [4:0] packet_reg_or_aux,
    input logic [63:0] packet_data,
    input logic [3:0] packet_data_count,

    output logic reg_valid,
    output logic reg_write,
    output logic [4:0] reg_addr,
    output logic [63:0] reg_wdata,
    output logic [7:0] reg_wstrb,
    input logic [63:0] reg_rdata,
    input logic [4:0] reg_status,

    output logic tx_valid,
    input logic tx_ready,
    output logic [6:0] tx_dstn,
    output logic [2:0] tx_cmd,
    output logic [4:0] tx_reg_or_aux,
    output logic [63:0] tx_data,
    output logic [3:0] tx_data_count,

    output logic irq_ack_valid,
    output logic [3:0] irq_ack_mask,
    output logic request_rejected,
    output logic response_overflow
);
    localparam int PTR_W = (RESPONSE_DEPTH > 1) ? $clog2(RESPONSE_DEPTH) : 1;
    localparam int COUNT_W = $clog2(RESPONSE_DEPTH + 1);
    typedef struct packed {
        logic [6:0] destination;
        logic [2:0] command;
        logic [4:0] status;
        logic [63:0] data;
        logic [3:0] count;
    } response_t;
    response_t fifo [0:RESPONSE_DEPTH-1];
    response_t response_in;
    logic [PTR_W-1:0] rd_ptr, wr_ptr;
    logic [COUNT_W-1:0] used;
    logic push, pop, room, request_ok, bad_request;

    function automatic logic [PTR_W-1:0] advance(input logic [PTR_W-1:0] ptr);
        if (ptr == PTR_W'(RESPONSE_DEPTH - 1)) return '0;
        return ptr + 1'b1;
    endfunction

    always_comb begin
        tx_valid = !rst && (used != 0);
        tx_dstn = '0;
        tx_cmd = '0;
        tx_reg_or_aux = '0;
        tx_data = '0;
        tx_data_count = '0;
        if (used != 0) begin
            tx_dstn = fifo[rd_ptr].destination;
            tx_cmd = fifo[rd_ptr].command;
            tx_reg_or_aux = fifo[rd_ptr].status;
            tx_data = fifo[rd_ptr].data;
            tx_data_count = fifo[rd_ptr].count;
        end
    end
    assign pop = tx_valid && tx_ready;
    assign room = (used < RESPONSE_DEPTH) || pop;

    always_comb begin
        request_ok = 1'b0;
        bad_request = 1'b0;
        if (packet_complete && !packet_malformed) begin
            case (packet_cmd)
                CMD_READ_REQ: begin
                    request_ok = (packet_data_count == 0);
                    bad_request = !request_ok;
                end
                CMD_WRITE_REQ: begin
                    // Zero payload is an explicit no-op write. Short writes
                    // update contiguous low byte lanes; block writes unsupported.
                    request_ok = (packet_data_count <= 8);
                    bad_request = !request_ok;
                end
                CMD_INTR_RESP: bad_request = (packet_data_count != 0);
                // Responses/interrupt requests are not register operations.
                CMD_READ_RESP, CMD_WRITE_RESP, CMD_INTR_REQ: begin end
                default: bad_request = 1'b1;
            endcase
        end
        push = !rst && request_ok && room;
        reg_valid = push;
        reg_write = (packet_cmd == CMD_WRITE_REQ);
        reg_addr = packet_reg_or_aux;
        reg_wdata = packet_data;
        reg_wstrb = '0;
        for (int b = 0; b < 8; b++)
            if (b < packet_data_count) reg_wstrb[b] = 1'b1;

        response_in = '0;
        response_in.destination = packet_src;
        response_in.command = reg_write ? CMD_WRITE_RESP : CMD_READ_RESP;
        response_in.status = reg_status;
        // Invalid reads return status without payload; valid reads snapshot
        // all eight bytes. Writes always produce a three-byte response.
        if (!reg_write && reg_status == 0) begin
            response_in.data = reg_rdata;
            response_in.count = 4'd8;
        end
    end

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            rd_ptr <= '0;
            wr_ptr <= '0;
            used <= '0;
            irq_ack_valid <= 1'b0;
            irq_ack_mask <= '0;
            request_rejected <= 1'b0;
            response_overflow <= 1'b0;
            for (int i = 0; i < RESPONSE_DEPTH; i++) fifo[i] <= '0;
        end else begin
            request_rejected <= bad_request || (request_ok && !room);
            irq_ack_valid <= packet_complete && !packet_malformed &&
                             packet_cmd == CMD_INTR_RESP && packet_data_count == 0;
            if (packet_complete && !packet_malformed &&
                packet_cmd == CMD_INTR_RESP && packet_data_count == 0)
                irq_ack_mask <= packet_reg_or_aux[3:0];
            // RX has no backpressure. Overflow is a visible integration error:
            // no bus write commits if its response cannot be buffered. The
            // requester must bound outstanding requests to available storage.
            if (request_ok && !room) response_overflow <= 1'b1;
            if (push) begin
                fifo[wr_ptr] <= response_in;
                wr_ptr <= advance(wr_ptr);
            end
            if (pop) rd_ptr <= advance(rd_ptr);
            case ({push, pop})
                2'b10: used <= used + 1'b1;
                2'b01: used <= used - 1'b1;
                default: begin end
            endcase
        end
    end
endmodule
