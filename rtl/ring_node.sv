module ring_node
    import ring_bus_pkg::*;
#(
    parameter logic [6:0] DEVICE_ADDR = 7'h00,
    // The professor's dd wrapper supplies a fixed address through a port.
    parameter bit USE_RUNTIME_ADDR = 1'b0,
    // Exactly one endpoint in a connected ring may seed the token.
    parameter bit TOKEN_SEED = (DEVICE_ADDR == 7'h00)
)(
    input logic clk,
    input logic rst,
    input logic [6:0] runtime_addr,
    input ring_word_t ring_in,
    output ring_word_t ring_out,

    // One-entry request queue. Hold valid and fields until valid && ready.
    // Counts above eight are not accepted. Source is always local_addr;
    // every transmitted packet passes the token in its Start byte.
    input logic tx_valid,
    output logic tx_ready,
    input logic [6:0] tx_dstn,
    input logic [2:0] tx_cmd,
    input logic [4:0] tx_reg_or_aux,
    input logic [63:0] tx_data,
    input logic [3:0] tx_data_count,
    output logic tx_busy,
    output logic tx_done,
    output logic token_owned,

    output logic packet_active,
    output logic packet_complete,
    output logic packet_malformed,
    output logic packet_token,
    output logic [6:0] packet_dstn,
    output logic [6:0] packet_src,
    output logic [2:0] packet_cmd,
    output logic [4:0] packet_reg_or_aux,
    output logic [63:0] packet_data,
    output logic [3:0] packet_data_count
);
    logic consume_packet, consume_packet_next;
    logic wire_active, wire_active_next;
    logic consume_word;
    logic token_owned_next, seed_pending, seed_pending_next;
    logic [2:0] response_grace;
    logic pending, accept_request, launch;
    logic [6:0] dstn_q;
    logic [2:0] cmd_q;
    logic [4:0] aux_q;
    logic [63:0] data_q;
    logic [3:0] count_q;
    logic serial_busy;
    ring_word_t serial_word, rx_word, ring_out_next;
    logic [6:0] local_addr;

    assign local_addr = USE_RUNTIME_ADDR ? runtime_addr : DEVICE_ADDR;

    assign tx_ready = !rst && !pending && (tx_data_count <= 4'd8);
    assign accept_request = tx_valid && tx_ready;
    assign tx_busy = pending || serial_busy;

    // Never inject into a packet being forwarded/consumed. The queue remains
    // pending if no token is available, including after a request without token.
    assign launch = !rst && pending && token_owned && !serial_busy &&
                    !wire_active && (ring_in.ctrl == CTRL_IDLE);

    always_comb begin
        consume_packet_next = consume_packet;
        wire_active_next = wire_active;
        consume_word = consume_packet;
        token_owned_next = token_owned;
        seed_pending_next = seed_pending;
        case (ring_in.ctrl)
            CTRL_START: begin
                consume_word = (ring_in.data[6:0] == local_addr);
                consume_packet_next = consume_word;
                wire_active_next = 1'b1;
            end
            CTRL_END, CTRL_IDLE: begin
                consume_packet_next = 1'b0;
                wire_active_next = 1'b0;
            end
            default: begin end
        endcase

        ring_out_next = ring_in;
        rx_word = '{ctrl: CTRL_IDLE, data: 8'h00};
        if (consume_word) begin
            ring_out_next = '{ctrl: CTRL_IDLE, data: 8'h00};
            rx_word = ring_in;
        end
        // Idle has no destination. An idle that aborts a malformed packet
        // must still forward/capture its token instead of discarding it.
        if (ring_in.ctrl == CTRL_IDLE)
            ring_out_next = '{ctrl: CTRL_IDLE, data: {ring_in.data[7], 7'b0}};

        // A local destination always captures an attached token. A node with
        // queued work may also capture it from a packet addressed elsewhere;
        // that packet is still forwarded, with only the Start token cleared.
        if (ring_in.ctrl == CTRL_START && ring_in.data[7] &&
            (consume_word || pending || accept_request)) begin
            token_owned_next = 1'b1;
            if (!consume_word) ring_out_next.data[7] = 1'b0;
        end
        if (ring_in.ctrl == CTRL_IDLE && ring_in.data[7] &&
            (pending || accept_request || serial_busy)) begin
            token_owned_next = 1'b1;
            ring_out_next.data[7] = 1'b0;
        end

        // RX can run concurrently (including self-addressed packets on short
        // rings), while TX takes ownership of this node's outgoing link.
        if (serial_busy) begin
            ring_out_next = serial_word;
            // Transfer ownership when Start actually enters the output link.
            if (serial_word.ctrl == CTRL_START)
                token_owned_next = 1'b0;
        end else if (!launch && !wire_active && ring_in.ctrl == CTRL_IDLE) begin
            if (seed_pending) begin
                ring_out_next = '{ctrl: CTRL_IDLE, data: 8'h80};
                seed_pending_next = 1'b0;
            end else if (token_owned && !pending && !accept_request &&
                         !packet_complete && !tx_done && response_grace == 0) begin
                // Allow the command handler to queue a response before the
                // captured token returns to the ring.
                ring_out_next = '{ctrl: CTRL_IDLE, data: 8'h80};
                token_owned_next = 1'b0;
            end
        end
    end

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            consume_packet <= 1'b0;
            wire_active <= 1'b0;
            token_owned <= 1'b0;
            seed_pending <= TOKEN_SEED && (!USE_RUNTIME_ADDR || runtime_addr == 7'h00);
            response_grace <= '0;
            ring_out <= '{ctrl: CTRL_IDLE, data: 8'h00};
            pending <= 1'b0;
            dstn_q <= '0;
            cmd_q <= '0;
            aux_q <= '0;
            data_q <= '0;
            count_q <= '0;
        end else begin
            consume_packet <= consume_packet_next;
            wire_active <= wire_active_next;
            token_owned <= token_owned_next;
            seed_pending <= seed_pending_next;
            if (packet_complete) response_grace <= 3'd4;
            else if (response_grace != 0) response_grace <= response_grace - 1'b1;
            ring_out <= ring_out_next;
            if (launch) pending <= 1'b0;
            if (accept_request) begin
                pending <= 1'b1;
                dstn_q <= tx_dstn;
                cmd_q <= tx_cmd;
                aux_q <= tx_reg_or_aux;
                data_q <= tx_data;
                count_q <= tx_data_count;
            end
        end
    end

    ring_packet_tx transmitter (
        .clk(clk), .rst(rst), .tx_start(launch), .tx_token(1'b1),
        .tx_dstn(dstn_q), .tx_src(local_addr), .tx_cmd(cmd_q),
        .tx_reg_or_aux(aux_q), .tx_data(data_q), .tx_data_count(count_q),
        .tx_word(serial_word), .tx_busy(serial_busy), .tx_done(tx_done)
    );
    ring_packet_rx receiver (
        .clk(clk), .rst(rst), .ring_in(rx_word),
        .packet_active(packet_active), .packet_complete(packet_complete),
        .packet_malformed(packet_malformed), .packet_token(packet_token),
        .packet_dstn(packet_dstn), .packet_src(packet_src),
        .packet_cmd(packet_cmd), .packet_reg_or_aux(packet_reg_or_aux),
        .packet_data(packet_data), .packet_data_count(packet_data_count)
    );
endmodule
