import ring_bus_pkg::*;
module ring_packet_tx (
    output ring_word_t tx_word,
    output logic tx_busy,
    output logic tx_done,
    input logic tx_start,
    input logic tx_token,
    input logic [6:0] tx_dstn,
    input logic [6:0] tx_src,
    input logic [2:0] tx_cmd,
    input logic [4:0] tx_reg_or_aux,
    input logic [63:0] tx_data,
    input logic [3:0] tx_data_count,
    input logic clk,
    input logic rst
);

typedef enum logic [2:0] {
    TX_IDLE, TX_START, TX_SOURCE, TX_COMMAND, TX_DATA
} tx_states;
tx_states Cstate, Nstate;

logic tx_done_next;
logic tx_token_reg;
logic [6:0] tx_dstn_reg, tx_src_reg;
logic [2:0] tx_cmd_reg;
logic [4:0] tx_reg_or_aux_reg;
logic [63:0] tx_data_reg;
logic [3:0] tx_data_count_reg;
// Zero-based index of the payload byte currently being sent (0 through 7).
logic [2:0] byte_index, byte_index_next;

always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
        Cstate <= TX_IDLE;
        tx_done <= 1'b0;
        byte_index <= '0;
        tx_token_reg <= '0;
        tx_dstn_reg <= '0;
        tx_src_reg <= '0;
        tx_cmd_reg <= '0;
        tx_reg_or_aux_reg <= '0;
        tx_data_reg <= '0;
        tx_data_count_reg <= '0;
    end else begin
        Cstate <= Nstate;
        tx_done <= tx_done_next;
        byte_index <= byte_index_next;
        // Snapshot the entire packet only when accepting a valid idle request.
        if (Cstate == TX_IDLE && tx_start && tx_data_count <= 4'd8) begin
            tx_token_reg <= tx_token;
            tx_dstn_reg <= tx_dstn;
            tx_src_reg <= tx_src;
            tx_cmd_reg <= tx_cmd;
            tx_reg_or_aux_reg <= tx_reg_or_aux;
            tx_data_reg <= tx_data;
            tx_data_count_reg <= tx_data_count;
        end
    end
end

// The word is driven from current state and captured fields. A downstream
// receiver samples it at the edge that advances this FSM to its next state.
always_comb begin
    Nstate = Cstate;
    byte_index_next = byte_index;
    tx_done_next = 1'b0;
    tx_word = '{ctrl: CTRL_IDLE, data: 8'h00};
    tx_busy = 1'b0;

    case (Cstate)
        TX_IDLE: begin
            byte_index_next = '0;
            if (tx_start && tx_data_count <= 4'd8)
                Nstate = TX_START;
        end
        TX_START: begin
            tx_busy = 1'b1;
            tx_word = '{ctrl: CTRL_START, data: {tx_token_reg, tx_dstn_reg}};
            Nstate = TX_SOURCE;
        end
        TX_SOURCE: begin
            tx_busy = 1'b1;
            tx_word = '{ctrl: CTRL_CONTINUE, data: {1'b0, tx_src_reg}};
            Nstate = TX_COMMAND;
        end
        TX_COMMAND: begin
            tx_busy = 1'b1;
            tx_word.data = {tx_cmd_reg, tx_reg_or_aux_reg};
            byte_index_next = '0;
            if (tx_data_count_reg == 0) begin
                tx_word.ctrl = CTRL_END;
                tx_done_next = 1'b1;
                Nstate = TX_IDLE;
            end else begin
                tx_word.ctrl = CTRL_CONTINUE;
                Nstate = TX_DATA;
            end
        end
        TX_DATA: begin
            tx_busy = 1'b1;
            tx_word.data = tx_data_reg[8 * byte_index +: 8];
            // Count is a length (1..8); index is a position (0..7).
            if ({1'b0, byte_index} == tx_data_count_reg - 4'd1) begin
                tx_word.ctrl = CTRL_END;
                tx_done_next = 1'b1;
                Nstate = TX_IDLE;
            end else begin
                tx_word.ctrl = CTRL_CONTINUE;
                byte_index_next = byte_index + 3'd1;
            end
        end
        default: begin
            Nstate = TX_IDLE;
            byte_index_next = '0;
        end
    endcase
end
endmodule
