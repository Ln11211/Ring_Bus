module tb_ring_system;
    timeunit 1ns; timeprecision 1ps;
    import ring_bus_pkg::*;
    logic clk = 0, rst = 0;
    always #2.5ns clk = ~clk;
    logic [47:0] ce = 0;
    logic [95:0] pulse;
    logic [47:0] interrupt_outstanding, response_overflow, request_rejected, packet_malformed;
    logic [14:0] routing_error;
    ring_word_t external_link [0:16];
    logic [15:0] valid, ready, busy, done, owned;
    logic [6:0] dstn [16];
    logic [2:0] cmd [16];
    logic [4:0] aux [16];
    logic [63:0] tx_data [16];
    logic [3:0] tx_count [16];
    logic [15:0] active, complete, malformed, token;
    logic [6:0] rx_dstn [16], src [16];
    logic [2:0] rx_cmd [16];
    logic [4:0] rx_aux [16];
    logic [63:0] rx_data [16];
    logic [3:0] rx_count [16];
    logic [47:0] timer_tokens, timer_owned;
    logic [23:0] base_tokens;
    logic [5:0] group_tokens;
    int visits [48], irq_count [48];
    logic [3:0] irq_seen [48];
    int expected_src [15], expected_status [15];
    logic [2:0] expected_cmd [15];
    logic [63:0] expected_data [15];
    bit waiting [15];
    int checks = 0, transactions = 0;
    bit monitor_enabled = 0, auto_ack = 1;
    typedef struct packed {logic [6:0] destination; logic [3:0] mask;} ack_t;
    ack_t ack_queue[$], discarded_ack;
    ring_system dut (
        .clk(clk), .rst(rst), .external_ring_in(external_link[16]),
        .external_ring_out(external_link[0]), .ce(ce), .pulse(pulse),
        .interrupt_outstanding(interrupt_outstanding), .response_overflow(response_overflow),
        .request_rejected(request_rejected), .packet_malformed(packet_malformed),
        .routing_error(routing_error)
    );
    for (genvar i = 0; i < 16; i++) begin : requesters
        ring_node #(.DEVICE_ADDR(7'h30 + 7'(i)), .TOKEN_SEED(1'b0)) node (
            .clk(clk), .rst(rst), .ring_in(external_link[i]), .ring_out(external_link[i+1]),
            .tx_valid(valid[i]), .tx_ready(ready[i]), .tx_busy(busy[i]), .tx_done(done[i]),
            .token_owned(owned[i]), .tx_dstn(dstn[i]), .tx_cmd(cmd[i]),
            .tx_reg_or_aux(aux[i]), .tx_data(tx_data[i]), .tx_data_count(tx_count[i]),
            .packet_active(active[i]), .packet_complete(complete[i]),
            .packet_malformed(malformed[i]), .packet_token(token[i]),
            .packet_dstn(rx_dstn[i]), .packet_src(src[i]), .packet_cmd(rx_cmd[i]),
            .packet_reg_or_aux(rx_aux[i]), .packet_data(rx_data[i]), .packet_data_count(rx_count[i])
        );
    end
    assign group_tokens[0] = (dut.groups[0].group_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.router.lower_ring_out.data[7];
    assign group_tokens[1] = (dut.groups[0].group_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.router.upper_ring_out.data[7];
    assign base_tokens[0] = (dut.groups[0].group_inst.bases[0].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[0].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[0].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[1] = (dut.groups[0].group_inst.bases[0].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[0].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[0].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[0] = (dut.groups[0].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[0] = dut.groups[0].group_inst.bases[0].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[1] = (dut.groups[0].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[1] = dut.groups[0].group_inst.bases[0].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[2] = (dut.groups[0].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[2] = dut.groups[0].group_inst.bases[0].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[3] = (dut.groups[0].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[3] = dut.groups[0].group_inst.bases[0].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[2] = (dut.groups[0].group_inst.bases[1].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[1].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[1].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[3] = (dut.groups[0].group_inst.bases[1].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[1].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[1].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[4] = (dut.groups[0].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[4] = dut.groups[0].group_inst.bases[1].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[5] = (dut.groups[0].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[5] = dut.groups[0].group_inst.bases[1].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[6] = (dut.groups[0].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[6] = dut.groups[0].group_inst.bases[1].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[7] = (dut.groups[0].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[7] = dut.groups[0].group_inst.bases[1].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[4] = (dut.groups[0].group_inst.bases[2].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[2].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[2].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[5] = (dut.groups[0].group_inst.bases[2].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[2].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[2].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[8] = (dut.groups[0].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[8] = dut.groups[0].group_inst.bases[2].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[9] = (dut.groups[0].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[9] = dut.groups[0].group_inst.bases[2].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[10] = (dut.groups[0].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[10] = dut.groups[0].group_inst.bases[2].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[11] = (dut.groups[0].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[11] = dut.groups[0].group_inst.bases[2].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[6] = (dut.groups[0].group_inst.bases[3].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[3].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[3].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[7] = (dut.groups[0].group_inst.bases[3].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[3].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[3].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[12] = (dut.groups[0].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[12] = dut.groups[0].group_inst.bases[3].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[13] = (dut.groups[0].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[13] = dut.groups[0].group_inst.bases[3].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[14] = (dut.groups[0].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[14] = dut.groups[0].group_inst.bases[3].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[15] = (dut.groups[0].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[0].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[0].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[15] = dut.groups[0].group_inst.bases[3].base_inst.timers[3].device.node.token_owned;
    assign group_tokens[2] = (dut.groups[1].group_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.router.lower_ring_out.data[7];
    assign group_tokens[3] = (dut.groups[1].group_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.router.upper_ring_out.data[7];
    assign base_tokens[8] = (dut.groups[1].group_inst.bases[0].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[0].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[0].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[9] = (dut.groups[1].group_inst.bases[0].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[0].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[0].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[16] = (dut.groups[1].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[16] = dut.groups[1].group_inst.bases[0].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[17] = (dut.groups[1].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[17] = dut.groups[1].group_inst.bases[0].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[18] = (dut.groups[1].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[18] = dut.groups[1].group_inst.bases[0].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[19] = (dut.groups[1].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[19] = dut.groups[1].group_inst.bases[0].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[10] = (dut.groups[1].group_inst.bases[1].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[1].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[1].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[11] = (dut.groups[1].group_inst.bases[1].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[1].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[1].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[20] = (dut.groups[1].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[20] = dut.groups[1].group_inst.bases[1].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[21] = (dut.groups[1].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[21] = dut.groups[1].group_inst.bases[1].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[22] = (dut.groups[1].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[22] = dut.groups[1].group_inst.bases[1].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[23] = (dut.groups[1].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[23] = dut.groups[1].group_inst.bases[1].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[12] = (dut.groups[1].group_inst.bases[2].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[2].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[2].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[13] = (dut.groups[1].group_inst.bases[2].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[2].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[2].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[24] = (dut.groups[1].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[24] = dut.groups[1].group_inst.bases[2].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[25] = (dut.groups[1].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[25] = dut.groups[1].group_inst.bases[2].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[26] = (dut.groups[1].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[26] = dut.groups[1].group_inst.bases[2].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[27] = (dut.groups[1].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[27] = dut.groups[1].group_inst.bases[2].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[14] = (dut.groups[1].group_inst.bases[3].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[3].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[3].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[15] = (dut.groups[1].group_inst.bases[3].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[3].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[3].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[28] = (dut.groups[1].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[28] = dut.groups[1].group_inst.bases[3].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[29] = (dut.groups[1].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[29] = dut.groups[1].group_inst.bases[3].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[30] = (dut.groups[1].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[30] = dut.groups[1].group_inst.bases[3].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[31] = (dut.groups[1].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[1].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[1].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[31] = dut.groups[1].group_inst.bases[3].base_inst.timers[3].device.node.token_owned;
    assign group_tokens[4] = (dut.groups[2].group_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.router.lower_ring_out.data[7];
    assign group_tokens[5] = (dut.groups[2].group_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.router.upper_ring_out.data[7];
    assign base_tokens[16] = (dut.groups[2].group_inst.bases[0].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[0].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[0].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[17] = (dut.groups[2].group_inst.bases[0].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[0].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[0].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[32] = (dut.groups[2].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[0].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[32] = dut.groups[2].group_inst.bases[0].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[33] = (dut.groups[2].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[0].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[33] = dut.groups[2].group_inst.bases[0].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[34] = (dut.groups[2].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[0].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[34] = dut.groups[2].group_inst.bases[0].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[35] = (dut.groups[2].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[0].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[35] = dut.groups[2].group_inst.bases[0].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[18] = (dut.groups[2].group_inst.bases[1].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[1].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[1].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[19] = (dut.groups[2].group_inst.bases[1].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[1].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[1].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[36] = (dut.groups[2].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[1].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[36] = dut.groups[2].group_inst.bases[1].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[37] = (dut.groups[2].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[1].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[37] = dut.groups[2].group_inst.bases[1].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[38] = (dut.groups[2].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[1].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[38] = dut.groups[2].group_inst.bases[1].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[39] = (dut.groups[2].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[1].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[39] = dut.groups[2].group_inst.bases[1].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[20] = (dut.groups[2].group_inst.bases[2].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[2].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[2].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[21] = (dut.groups[2].group_inst.bases[2].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[2].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[2].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[40] = (dut.groups[2].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[2].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[40] = dut.groups[2].group_inst.bases[2].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[41] = (dut.groups[2].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[2].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[41] = dut.groups[2].group_inst.bases[2].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[42] = (dut.groups[2].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[2].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[42] = dut.groups[2].group_inst.bases[2].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[43] = (dut.groups[2].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[2].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[43] = dut.groups[2].group_inst.bases[2].base_inst.timers[3].device.node.token_owned;
    assign base_tokens[22] = (dut.groups[2].group_inst.bases[3].base_inst.router.lower_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[3].base_inst.router.lower_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[3].base_inst.router.lower_ring_out.data[7];
    assign base_tokens[23] = (dut.groups[2].group_inst.bases[3].base_inst.router.upper_ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[3].base_inst.router.upper_ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[3].base_inst.router.upper_ring_out.data[7];
    assign timer_tokens[44] = (dut.groups[2].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[3].base_inst.timers[0].device.node.ring_out.data[7];
    assign timer_owned[44] = dut.groups[2].group_inst.bases[3].base_inst.timers[0].device.node.token_owned;
    assign timer_tokens[45] = (dut.groups[2].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[3].base_inst.timers[1].device.node.ring_out.data[7];
    assign timer_owned[45] = dut.groups[2].group_inst.bases[3].base_inst.timers[1].device.node.token_owned;
    assign timer_tokens[46] = (dut.groups[2].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[3].base_inst.timers[2].device.node.ring_out.data[7];
    assign timer_owned[46] = dut.groups[2].group_inst.bases[3].base_inst.timers[2].device.node.token_owned;
    assign timer_tokens[47] = (dut.groups[2].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_IDLE || dut.groups[2].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.ctrl == CTRL_START) && dut.groups[2].group_inst.bases[3].base_inst.timers[3].device.node.ring_out.data[7];
    assign timer_owned[47] = dut.groups[2].group_inst.bases[3].base_inst.timers[3].device.node.token_owned;
    task automatic check(input logic condition, input string message_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", message_text, $time);
        checks++;
    endtask
    task automatic transaction(input int peer, target, command_value, regnum, len,
                               input logic [63:0] value, expected_value = 0,
                               input int status_value = 0);
        int cycles;
        check(peer >= 0 && peer < 15, "Requester index in range");
        @(negedge clk);
        check(!waiting[peer], "Requester has no previous outstanding transaction");
        expected_src[peer] = target; expected_status[peer] = status_value;
        expected_cmd[peer] = command_value == CMD_WRITE_REQ ? CMD_WRITE_RESP : CMD_READ_RESP;
        expected_data[peer] = expected_value; waiting[peer] = 1;
        dstn[peer] = 7'(target); cmd[peer] = 3'(command_value); aux[peer] = 5'(regnum);
        tx_count[peer] = 4'(len); tx_data[peer] = value; valid[peer] = 1;
        do @(posedge clk); while (!ready[peer]);
        @(negedge clk); valid[peer] = 0;
        cycles = 0;
        while (waiting[peer] && cycles < 10000) begin @(negedge clk); cycles++; end
        check(!waiting[peer], "System transaction timeout");
    endtask
    task automatic await_irq(input int target, count_value);
        int cycles;
        cycles = 0;
        while (irq_count[target] < count_value && cycles < 10000) begin
            @(negedge clk); cycles++;
        end
        check(irq_count[target] >= count_value, "Expected interrupt delivered");
    endtask
    task automatic settle_irqs;
        int cycles;
        cycles = 0;
        while ((interrupt_outstanding != 0 || ack_queue.size() != 0) && cycles < 10000) begin
            @(negedge clk); cycles++;
        end
        repeat (200) @(negedge clk);
        check(interrupt_outstanding === 0 && ack_queue.size() == 0, "Interrupts acknowledged");
    endtask
    // Interrupt controller endpoint at 0x3F. Delaying auto_ack intentionally
    // emulates software-managed acknowledgement and tests outstanding gating.
    always @(negedge clk) begin
        valid[15] = 0;
        if (!rst && auto_ack && ack_queue.size() != 0) begin
            valid[15] = 1; dstn[15] = ack_queue[0].destination;
            cmd[15] = CMD_INTR_RESP; aux[15] = {1'b0, ack_queue[0].mask};
            tx_count[15] = 0; tx_data[15] = 0;
        end
    end
    always @(posedge clk) begin : monitor
        int tokens;
        ack_t ack;
        if (rst) ack_queue.delete();
        else if (monitor_enabled) begin
            if (valid[15] && ready[15]) discarded_ack = ack_queue.pop_front();
            #1ps;
            check(packet_malformed === 0 && malformed === 0, "No malformed packets in system");
            check(routing_error === 0, "No router output conflicts");
            check(response_overflow === 0 && request_rejected === 0, "No rejected transactions");
            tokens = $countones(timer_tokens) + $countones(timer_owned) +
                     $countones(base_tokens) + $countones(group_tokens) + $countones(owned);
            for (int i = 0; i < 16; i++) begin
                if ((external_link[i+1].ctrl == CTRL_IDLE || external_link[i+1].ctrl == CTRL_START) &&
                    external_link[i+1].data[7]) tokens++;
                if (i < 15 && complete[i]) begin
                    check(waiting[i], "No duplicate/unexpected response");
                    check(src[i] == expected_src[i] && rx_dstn[i] == 7'h30 + 7'(i) &&
                          rx_cmd[i] === expected_cmd[i] && rx_aux[i] == expected_status[i],
                          "Response source/destination/command/status");
                    if (expected_cmd[i] == CMD_READ_RESP && expected_status[i] == 0)
                        check(rx_count[i] == 8 && rx_data[i] === expected_data[i], "Read data scoreboard");
                    else check(rx_count[i] == 0, "Status-only response");
                    waiting[i] = 0; transactions++;
                end
            end
            check(tokens == 1, "Exactly one token across all hierarchy levels");
            for (int i = 0; i < 48; i++) if (timer_tokens[i] || timer_owned[i]) visits[i]++;
            if (complete[15]) begin
                check(rx_cmd[15] == CMD_INTR_REQ && src[15] < 48 && rx_count[15] == 0,
                      "Interrupt packet at controller");
                irq_count[src[15]]++; irq_seen[src[15]] |= rx_aux[15][3:0];
                ack.destination = src[15]; ack.mask = rx_aux[15][3:0];
                ack_queue.push_back(ack);
            end
        end
    end
    initial begin
        logic [63:0] saved [48];
        int baseline, target, peer_id, length_value;
        logic [31:0] random_state;
        logic [63:0] random_data;
        for (int p = 0; p < 16; p++) begin
            valid[p] = 0; dstn[p] = 0; cmd[p] = 0; aux[p] = 0; tx_data[p] = 0; tx_count[p] = 0;
            if (p < 15) waiting[p] = 0;
        end
        for (int t = 0; t < 48; t++) begin visits[t] = 0; irq_count[t] = 0; irq_seen[t] = 0; end
        #1ns; rst = 1;
        repeat (2) @(negedge clk);
        rst = 0;
        @(posedge clk); #2ps; monitor_enabled = 1;
        repeat (250) @(negedge clk);
        for (int t = 0; t < 48; t++) check(visits[t] > 0, "Idle token visits every timer");
        for (int t = 0; t < 48; t++) begin
            saved[t] = 64'hFEDCBA9876540000 | 64'(t);
            saved[t][63:48] = '0; // Register 1 implements only 48 bits.
            transaction(t%15, t, CMD_WRITE_REQ, 1, 8,
                        64'hFEDCBA9876540000 | 64'(t));
            transaction((t+1)%15, t, CMD_READ_REQ, 1, 0, 0, saved[t]);
            transaction((t+2)%15, t, CMD_WRITE_REQ, 1, 2, 64'h1234);
            saved[t][15:0] = 16'h1234;
            transaction((t+3)%15, t, CMD_READ_REQ, 1, 0, 0, saved[t]);
        end
        for (int r = 8; r < 32; r++) begin
            transaction(r%15, r%48, CMD_READ_REQ, r, 0, 0, 0, 4);
            transaction(r%15, r%48, CMD_WRITE_REQ, r, 8, '1, 0, 4);
        end
        // Reproducible pseudo-random partial writes/readback across all groups.
        random_state = 32'hA17C95E3;
        for (int n = 0; n < 100; n++) begin
            random_state = {random_state[30:0], random_state[31] ^ random_state[21] ^
                            random_state[1] ^ random_state[0]};
            target = int'(random_state[7:0]) % 48;
            peer_id = int'(random_state[15:8]) % 15;
            length_value = int'(random_state[23:16]) % 9;
            random_data = {random_state, ~random_state};
            transaction(peer_id, target, CMD_WRITE_REQ, 1, length_value, random_data);
            for (int b = 0; b < length_value; b++) saved[target][8*b +: 8] = random_data[8*b +: 8];
            saved[target][63:48] = '0;
            transaction(peer_id, target, CMD_READ_REQ, 1, 0, 0, saved[target]);
        end
        // All 15 CPU requester addresses target the same timer concurrently.
        baseline = transactions;
        for (int p = 0; p < 15; p++) begin
            automatic int peer = p;
            fork
                transaction(peer, 20, CMD_READ_REQ, 1, 0, 0, saved[20]);
            join_none
        end
        wait fork;
        check(transactions == baseline + 15, "All concurrent requesters completed");
        // One-shot accumulator overflow: bit63 enable, bit62 stop-on-overflow.
        baseline = irq_count[0];
        transaction(0, 0, CMD_WRITE_REQ, 1, 8, 1);
        transaction(0, 0, CMD_WRITE_REQ, 0, 8, 64'hC000FFFFFFFFFFFE);
        await_irq(0, baseline+1); settle_irqs();
        transaction(0, 0, CMD_READ_REQ, 0, 0, 0, 64'h4000000000000000);
        check(irq_seen[0][3], "Accumulator overflow interrupt");
        // Independently exercise both pulse outputs, with low disabled first.
        for (int p = 0; p < 2; p++) begin
            baseline = irq_count[0];
            transaction(0, 0, CMD_WRITE_REQ, 2+2*p, 8, 0);
            transaction(0, 0, CMD_WRITE_REQ, 3+2*p, 8, 64'h0001000000000000);
            transaction(0, 0, CMD_WRITE_REQ, 0, 8, 1);
            transaction(0, 0, CMD_WRITE_REQ, 2+2*p, 8, 1);
            transaction(0, 0, CMD_WRITE_REQ, 3+2*p, 8, 0);
            await_irq(0, baseline+1); settle_irqs();
            check(pulse[p] && irq_seen[0][p], "Pulse rises and interrupts");
            transaction(0, 0, CMD_WRITE_REQ, 3+2*p, 8, 1);
            check(!pulse[p], "Pulse returns low");
        end
        baseline = irq_count[0];
        transaction(0, 0, CMD_WRITE_REQ, 6, 8, 64'h0003FFFFFFFFFFFE);
        @(negedge clk); ce[0] = 1;
        @(negedge clk); ce[0] = 0;
        @(negedge clk); ce[0] = 1;
        @(negedge clk); ce[0] = 0;
        await_irq(0, baseline+1); settle_irqs();
        transaction(0, 0, CMD_READ_REQ, 6, 0, 0, 64'h0003000000000000);
        check(irq_seen[0] == 4'hF, "All four interrupt causes observed");
        transaction(0, 0, CMD_READ_REQ, 7, 0, 0, 0);
        // A repeated software event while outstanding must survive the ACK.
        auto_ack = 0; baseline = irq_count[33];
        transaction(1, 33, CMD_WRITE_REQ, 7, 8, 8);
        await_irq(33, baseline+1);
        transaction(2, 33, CMD_WRITE_REQ, 7, 8, 8);
        repeat (250) @(negedge clk);
        check(irq_count[33] == baseline+1 && interrupt_outstanding[33],
              "No second interrupt before acknowledgement");
        auto_ack = 1;
        await_irq(33, baseline+2); settle_irqs();
        transaction(0, 33, CMD_READ_REQ, 7, 0, 0, 0);
        // Reset the complete hierarchy and demonstrate fresh token startup.
        @(negedge clk); rst = 1; monitor_enabled = 0;
        #1ps; check(pulse === 0 && interrupt_outstanding === 0, "System asynchronous reset");
        repeat (2) @(negedge clk);
        rst = 0;
        @(posedge clk); #2ps; monitor_enabled = 1;
        transaction(14, 47, CMD_READ_REQ, 1, 0, 0, 0);
        repeat (200) @(negedge clk);
        $display("PASS: full 48-timer system, %0d checks, %0d transactions", checks, transactions);
        $finish;
    end
    initial begin #5ms; $fatal(1, "Full-system watchdog"); end
endmodule
