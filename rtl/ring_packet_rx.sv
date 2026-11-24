import ring_bus_pkg::*;
module ring_packet_rx (
    output logic packet_active,
    output logic packet_complete,
    output logic packet_malformed,
    output logic packet_token,
    output logic [6:0] packet_dstn,
    output logic [6:0] packet_src,
    output logic [2:0] packet_cmd,
    output logic [4:0] packet_reg_or_aux,
    output logic [63:0] packet_data,
    output logic [3:0] packet_data_count,
    input logic clk,
    input logic rst,
    input ring_word_t ring_in
);

typedef enum logic [1:0] {RX_IDLE, RX_SOURCE, RX_COMMAND, RX_DATA} rx_states;
rx_states Cstate, Nstate;

logic packet_active_next;
logic packet_complete_next;
logic packet_malformed_next;
logic packet_token_next;
logic [6:0] packet_dstn_next;
logic [6:0] packet_src_next;
logic [2:0] packet_cmd_next;
logic [4:0] packet_reg_or_aux_next;
logic [63:0] packet_data_next;
logic [3:0] packet_data_count_next;

// Only this block owns the state and output registers.
always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
        Cstate <= RX_IDLE;
        packet_active <= '0;
        packet_complete <= '0;
        packet_malformed <= '0;
        packet_token <= '0;
        packet_dstn <= '0;
        packet_src <= '0;
        packet_cmd <= '0;
        packet_reg_or_aux <= '0;
        packet_data <= '0;
        packet_data_count <= '0;
    end else begin
        Cstate <= Nstate;
        packet_active <= packet_active_next;
        packet_complete <= packet_complete_next;
        packet_malformed <= packet_malformed_next;
        packet_token <= packet_token_next;
        packet_dstn <= packet_dstn_next;
        packet_src <= packet_src_next;
        packet_cmd <= packet_cmd_next;
        packet_reg_or_aux <= packet_reg_or_aux_next;
        packet_data <= packet_data_next;
        packet_data_count <= packet_data_count_next;
    end
end

always_comb begin
    Nstate = Cstate;
    packet_active_next = packet_active;
    packet_complete_next = '0;
    packet_malformed_next = '0;
    packet_token_next = packet_token;
    packet_dstn_next = packet_dstn;
    packet_src_next = packet_src;
    packet_cmd_next = packet_cmd;
    packet_reg_or_aux_next = packet_reg_or_aux;
    packet_data_next = packet_data;
    packet_data_count_next = packet_data_count;

    // A new Start replaces any unfinished packet and reports the interruption.
    if (ring_in.ctrl == CTRL_START) begin
        packet_malformed_next = (Cstate != RX_IDLE);
        packet_token_next = ring_in.data[7];
        packet_dstn_next = ring_in.data[6:0];
        packet_src_next = '0;
        packet_cmd_next = '0;
        packet_reg_or_aux_next = '0;
        packet_data_next = '0;
        packet_data_count_next = '0;
        packet_active_next = 1'b1;
        Nstate = RX_SOURCE;
    end else begin
        case (Cstate)
            RX_IDLE: begin
                packet_active_next = 1'b0;
                if (ring_in.ctrl != CTRL_IDLE)
                    packet_malformed_next = 1'b1;
            end
            RX_SOURCE: begin
                if (ring_in.ctrl == CTRL_CONTINUE && !ring_in.data[7]) begin
                    packet_src_next = ring_in.data[6:0];
                    Nstate = RX_COMMAND;
                end else begin
                    packet_malformed_next = 1'b1;
                    packet_active_next = 1'b0;
                    Nstate = RX_IDLE;
                end
            end
            RX_COMMAND: begin
                if (ring_in.ctrl == CTRL_CONTINUE || ring_in.ctrl == CTRL_END) begin
                    packet_cmd_next = ring_in.data[7:5];
                    packet_reg_or_aux_next = ring_in.data[4:0];
                    if (ring_in.ctrl == CTRL_END) begin
                        packet_complete_next = 1'b1;
                        packet_active_next = 1'b0;
                        Nstate = RX_IDLE;
                    end else begin
                        Nstate = RX_DATA;
                    end
                end else begin
                    packet_malformed_next = 1'b1;
                    packet_active_next = 1'b0;
                    Nstate = RX_IDLE;
                end
            end
            RX_DATA: begin
                // End includes a payload byte. Continue on byte eight implies
                // an oversized packet, so reject it before writing the buffer.
                if ((ring_in.ctrl == CTRL_END && packet_data_count < 8) ||
                    (ring_in.ctrl == CTRL_CONTINUE && packet_data_count < 7)) begin
                    packet_data_next[8 * packet_data_count +: 8] = ring_in.data;
                    packet_data_count_next = packet_data_count + 1'b1;
                    if (ring_in.ctrl == CTRL_END) begin
                        packet_complete_next = 1'b1;
                        packet_active_next = 1'b0;
                        Nstate = RX_IDLE;
                    end
                end else begin
                    packet_malformed_next = 1'b1;
                    packet_active_next = 1'b0;
                    Nstate = RX_IDLE;
                end
            end
            default: begin
                packet_malformed_next = 1'b1;
                packet_active_next = 1'b0;
                Nstate = RX_IDLE;
            end
        endcase
    end
end
endmodule
