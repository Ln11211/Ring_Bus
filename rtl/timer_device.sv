module timer_device
    import ring_bus_pkg::*;
#(
    parameter logic [6:0] DEVICE_ADDR = 7'h00,
    parameter bit USE_RUNTIME_ADDR = 1'b0,
    parameter bit TOKEN_SEED = (DEVICE_ADDR == 0),
    // Spec says bits 64/63 in a 64-bit register: default assumes one-based
    // numbering for these two controls. Override after instructor clarification.
    parameter int ENABLE_BIT = 63,
    parameter int STOP_BIT = 62,
    parameter int PULSE_STATE_BIT = 63,
    parameter bit PULSE_LOW_WINS = 1'b1,
    // Experimental setting for the child/teen reference model: count phase
    // wraps even while register 0 disables the architectural accumulator.
    parameter bit COUNT_PHASE_WHEN_DISABLED = 1'b0,
    parameter bit SUPPRESS_COMPAT_SIGN_IRQ = 1'b0,
    parameter int RESPONSE_DEPTH = 16,
    parameter logic [6:0] IRQ_DEST = 7'h3F
)(
    input logic clk,
    input logic rst,
    input logic [6:0] runtime_addr,
    input ring_word_t ring_in,
    output ring_word_t ring_out,
    input logic ce,
    output logic [1:0] pulse,
    output logic [3:0] interrupt_pending,
    output logic interrupt_outstanding,
    output logic response_overflow,
    output logic request_rejected,
    output logic packet_malformed
);
    logic packet_active, packet_complete, packet_token;
    logic [6:0] packet_dstn, packet_src;
    logic [2:0] packet_cmd;
    logic [4:0] packet_reg_or_aux;
    logic [63:0] packet_data;
    logic [3:0] packet_data_count;
    logic reg_valid, reg_write;
    logic [4:0] reg_addr, reg_status;
    logic [63:0] reg_wdata, reg_rdata;
    logic [7:0] reg_wstrb, hw_write_enable;
    logic [63:0] hw_next_value [0:7], registers [0:7];
    logic irq_ack_valid;
    logic [3:0] irq_ack_mask;
    logic resp_valid, resp_ready;
    logic [6:0] resp_dstn;
    logic [2:0] resp_cmd;
    logic [4:0] resp_aux;
    logic [63:0] resp_data;
    logic [3:0] resp_count;
    logic irq_valid, irq_ready;
    logic [3:0] irq_mask, irq_next, events;
    logic [47:0] accumulator_next, counter_next;
    logic enable_next, overflow, sign_change;
    logic [47:0] counter_phase;
    logic [48:0] counter_phase_sum;
    logic counter_overflow;
    logic compat_counter_mode;
    logic [1:0] pulse_next, pulse_rise;
    logic tx_valid, tx_ready, tx_busy, tx_done, token_owned;
    logic [6:0] tx_dstn;
    logic [2:0] tx_cmd;
    logic [4:0] tx_reg_or_aux;
    logic [63:0] tx_data;
    logic [3:0] tx_data_count;
    logic prefer_irq, can_load, choose_irq;

    ring_node #(.DEVICE_ADDR(DEVICE_ADDR), .USE_RUNTIME_ADDR(USE_RUNTIME_ADDR),
                .TOKEN_SEED(TOKEN_SEED)) node (
        .clk(clk), .rst(rst), .runtime_addr(runtime_addr),
        .ring_in(ring_in), .ring_out(ring_out),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready),
        .tx_busy(tx_busy),
        .tx_done(tx_done),
        .token_owned(token_owned),
        .tx_dstn(tx_dstn),
        .tx_cmd(tx_cmd),
        .tx_reg_or_aux(tx_reg_or_aux),
        .tx_data(tx_data),
        .tx_data_count(tx_data_count),
        .packet_active(packet_active),
        .packet_complete(packet_complete),
        .packet_malformed(packet_malformed),
        .packet_token(packet_token),
        .packet_dstn(packet_dstn),
        .packet_src(packet_src),
        .packet_cmd(packet_cmd),
        .packet_reg_or_aux(packet_reg_or_aux),
        .packet_data(packet_data),
        .packet_data_count(packet_data_count));
    timer_bus_adapter #(.RESPONSE_DEPTH(RESPONSE_DEPTH)) adapter (
        .clk(clk), .rst(rst),
        .packet_complete(packet_complete),
        .packet_malformed(packet_malformed),
        .packet_src(packet_src),
        .packet_cmd(packet_cmd),
        .packet_reg_or_aux(packet_reg_or_aux),
        .packet_data(packet_data),
        .packet_data_count(packet_data_count),
        .reg_valid(reg_valid),
        .reg_write(reg_write),
        .reg_addr(reg_addr),
        .reg_wdata(reg_wdata),
        .reg_wstrb(reg_wstrb),
        .reg_rdata(reg_rdata),
        .reg_status(reg_status),
        .irq_ack_valid(irq_ack_valid),
        .irq_ack_mask(irq_ack_mask),
        .request_rejected(request_rejected),
        .response_overflow(response_overflow),
        .tx_valid(resp_valid),
        .tx_ready(resp_ready),
        .tx_dstn(resp_dstn),
        .tx_cmd(resp_cmd),
        .tx_reg_or_aux(resp_aux),
        .tx_data(resp_data),
        .tx_data_count(resp_count));
    timer_regfile #(.EXTERNAL_IRQ_STATE(1'b1), .MASK_UNUSED_BITS(1'b1)) regfile (.*);
    timer_prescaler prescaler (
        .accumulator(registers[0][47:0]), .phase_increment(registers[1][47:0]),
        .enable(registers[0][ENABLE_BIT]), .stop_on_overflow(registers[0][STOP_BIT]),
        .accumulator_next(accumulator_next), .enable_next(enable_next), .overflow(overflow)
    );
    assign counter_phase_sum = {1'b0, counter_phase} + {1'b0, registers[1][47:0]};
    always_ff @(posedge clk or posedge rst) begin
        if (rst) counter_phase <= '0;
        else counter_phase <= counter_phase_sum[47:0];
    end
    assign counter_overflow = (COUNT_PHASE_WHEN_DISABLED &&
        !registers[0][ENABLE_BIT]) ? counter_phase_sum[48] : overflow;
    assign compat_counter_mode = (registers[6][50:48] == 3'd1) ||
                                 (registers[6][50:48] == 3'd2);
    for (genvar p = 0; p < 2; p++) begin : pulses
        timer_pulse_gen #(.LOW_WINS(PULSE_LOW_WINS)) generator (
            .accumulator(registers[0][47:0]),
            .high_threshold(registers[2+2*p][48:0]),
            .low_threshold(registers[3+2*p][48:0]),
            .pulse_state(registers[2+2*p][PULSE_STATE_BIT]),
            .pulse_next(pulse_next[p]), .rise_event(pulse_rise[p])
        );
        assign pulse[p] = registers[2+2*p][PULSE_STATE_BIT];
    end
    timer_event_counter event_counter (
        .clk(clk), .rst(rst), .ce(ce), .prescaler_overflow(counter_overflow),
        .counter(registers[6][47:0]),
        .mode(registers[6][50:48]), .counter_next(counter_next), .sign_change(sign_change)
    );
    assign events = {overflow,
                     sign_change && !(SUPPRESS_COMPAT_SIGN_IRQ &&
                         COUNT_PHASE_WHEN_DISABLED && !registers[0][ENABLE_BIT] &&
                         compat_counter_mode),
                     pulse_rise[1], pulse_rise[0]};
    assign interrupt_pending = registers[7][3:0];
    timer_interrupts interrupts (
        .clk(clk), .rst(rst), .pending(interrupt_pending), .events(events),
        .sw_write(reg_valid && reg_write && reg_addr == 7 && reg_wstrb[0]),
        .sw_value(reg_wdata[3:0]), .ack_valid(irq_ack_valid), .ack_mask(irq_ack_mask),
        .pending_next(irq_next), .request_valid(irq_valid), .request_ready(irq_ready),
        .request_mask(irq_mask), .outstanding(interrupt_outstanding)
    );
    always_comb begin
        hw_write_enable = 8'b11010101; // registers 0, 2, 4, 6, 7
        for (int r = 0; r < 8; r++) hw_next_value[r] = registers[r];
        hw_next_value[0][47:0] = accumulator_next;
        hw_next_value[0][ENABLE_BIT] = enable_next;
        hw_next_value[2][PULSE_STATE_BIT] = pulse_next[0];
        hw_next_value[4][PULSE_STATE_BIT] = pulse_next[1];
        hw_next_value[6][47:0] = counter_next;
        hw_next_value[7] = {60'b0, irq_next};
    end

    // A registered arbitration slot keeps valid/data stable under node
    // backpressure. Round-robin selection prevents interrupt starvation.
    assign can_load = !tx_valid || tx_ready;
    assign choose_irq = irq_valid && (!resp_valid || prefer_irq);
    assign irq_ready = !rst && can_load && choose_irq;
    assign resp_ready = !rst && can_load && !choose_irq;
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            tx_valid <= 1'b0; prefer_irq <= 1'b0;
            tx_dstn <= '0; tx_cmd <= '0; tx_reg_or_aux <= '0;
            tx_data <= '0; tx_data_count <= '0;
        end else if (can_load) begin
            tx_valid <= irq_valid || resp_valid;
            if (choose_irq) begin
                tx_dstn <= IRQ_DEST; tx_cmd <= CMD_INTR_REQ;
                tx_reg_or_aux <= {1'b0, irq_mask}; tx_data <= '0; tx_data_count <= 0;
                prefer_irq <= 1'b0;
            end else if (resp_valid) begin
                tx_dstn <= resp_dstn; tx_cmd <= resp_cmd; tx_reg_or_aux <= resp_aux;
                tx_data <= resp_data; tx_data_count <= resp_count;
                prefer_irq <= 1'b1;
            end
        end
    end
endmodule
