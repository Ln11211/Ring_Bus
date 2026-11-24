module tb_timer_bus_ring;
    timeunit 1ns;
    timeprecision 1ps;
    import ring_bus_pkg::*;
    logic clk = 0, rst = 0;
    ring_word_t link [2];
    logic [1:0] tx_valid, tx_ready, tx_busy, tx_done, token_owned;
    logic [6:0] tx_dstn [2];
    logic [2:0] tx_cmd [2];
    logic [4:0] tx_reg_or_aux [2];
    logic [63:0] tx_data [2];
    logic [3:0] tx_data_count [2];
    logic [1:0] packet_active, packet_complete, packet_malformed, packet_token;
    logic [6:0] packet_dstn [2], packet_src [2];
    logic [2:0] packet_cmd [2];
    logic [4:0] packet_reg_or_aux [2];
    logic [63:0] packet_data [2];
    logic [3:0] packet_data_count [2];
    logic reg_valid, reg_write;
    logic [4:0] reg_addr, reg_status;
    logic [63:0] reg_wdata, reg_rdata;
    logic [7:0] reg_wstrb;
    logic [7:0] hw_write_enable = 0;
    logic [63:0] hw_next_value [0:7], registers [0:7], model [0:7];
    logic irq_ack_valid, request_rejected, response_overflow;
    logic [3:0] irq_ack_mask;
    int checks = 0, transactions = 0;
    bit monitor_enabled = 0;
    logic [31:0] prng = 32'h12345678;
    always #2.5ns clk = ~clk;
    for (genvar i = 0; i < 2; i++) begin : nodes
        ring_node #(.DEVICE_ADDR(i == 0 ? 7'h70 : 7'h05), .TOKEN_SEED(i == 0)) node (
            .clk(clk), .rst(rst), .ring_in(link[1-i]), .ring_out(link[i]),
            .tx_valid(tx_valid[i]),
            .tx_ready(tx_ready[i]),
            .tx_busy(tx_busy[i]),
            .tx_done(tx_done[i]),
            .token_owned(token_owned[i]),
            .tx_dstn(tx_dstn[i]),
            .tx_cmd(tx_cmd[i]),
            .tx_reg_or_aux(tx_reg_or_aux[i]),
            .tx_data(tx_data[i]),
            .tx_data_count(tx_data_count[i]),
            .packet_active(packet_active[i]),
            .packet_complete(packet_complete[i]),
            .packet_malformed(packet_malformed[i]),
            .packet_token(packet_token[i]),
            .packet_dstn(packet_dstn[i]),
            .packet_src(packet_src[i]),
            .packet_cmd(packet_cmd[i]),
            .packet_reg_or_aux(packet_reg_or_aux[i]),
            .packet_data(packet_data[i]),
            .packet_data_count(packet_data_count[i]));
    end
    timer_bus_adapter adapter (
        .clk(clk), .rst(rst),
        .packet_complete(packet_complete[1]),
        .packet_malformed(packet_malformed[1]),
        .packet_src(packet_src[1]),
        .packet_cmd(packet_cmd[1]),
        .packet_reg_or_aux(packet_reg_or_aux[1]),
        .packet_data(packet_data[1]),
        .packet_data_count(packet_data_count[1]),
        .tx_valid(tx_valid[1]),
        .tx_ready(tx_ready[1]),
        .tx_dstn(tx_dstn[1]),
        .tx_cmd(tx_cmd[1]),
        .tx_reg_or_aux(tx_reg_or_aux[1]),
        .tx_data(tx_data[1]),
        .tx_data_count(tx_data_count[1]),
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
        .response_overflow(response_overflow));
    timer_regfile regfile (.*);
    task automatic check(input logic condition, input string description_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", description_text, $time);
        checks++;
    endtask
    task automatic transaction(input logic write_op, input int addr, len,
                               input logic [63:0] value);
        int cycles;
        logic [63:0] expected_read;
        expected_read = addr < 8 ? model[addr] : 0;
        @(negedge clk);
        tx_dstn[0] = 7'h05; tx_cmd[0] = write_op ? CMD_WRITE_REQ : CMD_READ_REQ;
        tx_reg_or_aux[0] = 5'(addr); tx_data[0] = value; tx_data_count[0] = 4'(len);
        tx_valid[0] = 1;
        do @(posedge clk); while (!tx_ready[0]);
        @(negedge clk); tx_valid[0] = 0;
        cycles = 0;
        while (!packet_complete[0] && cycles < 300) begin
            @(negedge clk); cycles++;
        end
        check(packet_complete[0], "Response timeout");
        check(packet_src[0] === 7'h05 && packet_dstn[0] === 7'h70 &&
              packet_cmd[0] === (write_op ? CMD_WRITE_RESP : CMD_READ_RESP) &&
              packet_reg_or_aux[0] === (addr < 8 ? 5'h00 : 5'h04), "Response header/status");
        if (!write_op && addr < 8)
            check(packet_data_count[0] === 8 && packet_data[0] === expected_read,
                  "Read returned expected snapshot");
        else check(packet_data_count[0] === 0, "Status-only response");
        transactions++;
    endtask
    always @(posedge clk) begin : monitor
        int tokens;
        if (rst) begin
            for (int r = 0; r < 8; r++) model[r] = 0;
        end else if (monitor_enabled) begin
            // Reference update only after a complete request has arrived.
            if (packet_complete[1] && packet_cmd[1] == CMD_WRITE_REQ &&
                packet_reg_or_aux[1] < 8) begin
                for (int b = 0; b < packet_data_count[1]; b++)
                    model[packet_reg_or_aux[1]][8*b +: 8] = packet_data[1][8*b +: 8];
                model[7] &= 64'hF;
            end
            #1ps;
            tokens = 0;
            for (int i = 0; i < 2; i++) begin
                tokens += int'(token_owned[i]);
                if ((link[i].ctrl == CTRL_START || link[i].ctrl == CTRL_IDLE) &&
                    link[i].data[7]) tokens++;
            end
            check(tokens == 1, "Token conservation during register transactions");
            check(packet_malformed === 0 && !request_rejected && !response_overflow,
                  "No packet/adapter errors");
            for (int r = 0; r < 8; r++)
                check(registers[r] === model[r], "Atomic write and preserved byte lanes");
        end
    end
    initial begin
        for (int r = 0; r < 8; r++) begin hw_next_value[r] = 0; model[r] = 0; end
        tx_valid[0] = 0; tx_dstn[0] = 0; tx_cmd[0] = 0; tx_reg_or_aux[0] = 0;
        tx_data[0] = 0; tx_data_count[0] = 0;
        #1ns; rst = 1;
        repeat (2) @(negedge clk);
        rst = 0;
        @(posedge clk); #2ps; monitor_enabled = 1;
        for (int r = 0; r < 8; r++) begin
            transaction(0, r, 0, 0);
            transaction(1, r, 8, 64'hFEDCBA9876543210 ^ 64'(r));
            transaction(0, r, 0, 0);
            for (int len = 0; len <= 8; len++) begin
                transaction(1, r, len, 64'h8081828384858687 ^ 64'(len));
                transaction(0, r, 0, 0);
            end
        end
        for (int r = 8; r < 32; r++) begin
            transaction(1, r, 8, '1);
            transaction(0, r, 0, 0);
        end
        for (int n = 0; n < 100; n++) begin
            prng = {prng[30:0], prng[31] ^ prng[21] ^ prng[1] ^ prng[0]};
            if (prng[0]) transaction(1, int'(prng[6:2]), int'(prng[15:8]) % 9, {prng, ~prng});
            else transaction(0, int'(prng[6:2]), 0, 0);
        end
        repeat (20) @(negedge clk);
        check(tx_busy === 0 && packet_active === 0, "Return to idle after responses");
        $display("PASS: timer bus ring, %0d checks, %0d transactions", checks, transactions);
        $finish;
    end
    initial begin #200us; $fatal(1, "Timer ring watchdog"); end
endmodule
