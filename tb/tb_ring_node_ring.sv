module tb_ring_node_ring;
    timeunit 1ns;
    timeprecision 1ps;
    import ring_bus_pkg::*;
    localparam int N = 4;
    logic clk = 0, rst = 0;
    ring_word_t link [N];
    logic [N-1:0] valid = '0, ready, busy, done, owned;
    logic [6:0] dstn [N];
    logic [2:0] cmd [N];
    logic [4:0] aux [N];
    logic [63:0] data_in [N];
    logic [3:0] count [N];
    logic [N-1:0] active, complete, malformed, token;
    logic [6:0] rx_dstn [N], src [N];
    logic [2:0] rx_cmd [N];
    logic [4:0] rx_aux [N];
    logic [63:0] data_out [N];
    logic [3:0] rx_count [N];
    int expected_dest [N], expected_count [N], expected_cmd [N];
    logic [63:0] expected_data [N];
    bit outstanding [N];
    int received = 0, checks = 0;
    bit monitor_enabled = 0;
    int token_visits [N];
    logic [N-1:0] serial_active;
    always #2.5ns clk = ~clk;
    for (genvar i = 0; i < N; i++) begin : nodes
        assign serial_active[i] = dut.serial_busy;
        ring_node #(.DEVICE_ADDR(7'(i))) dut (
            .clk(clk), .rst(rst), .ring_in(link[(i+N-1)%N]), .ring_out(link[i]),
            .tx_valid(valid[i]), .tx_ready(ready[i]), .tx_dstn(dstn[i]),
            .tx_cmd(cmd[i]), .tx_reg_or_aux(aux[i]), .tx_data(data_in[i]),
            .tx_data_count(count[i]), .tx_busy(busy[i]), .tx_done(done[i]),
            .token_owned(owned[i]), .packet_active(active[i]),
            .packet_complete(complete[i]), .packet_malformed(malformed[i]),
            .packet_token(token[i]), .packet_dstn(rx_dstn[i]), .packet_src(src[i]),
            .packet_cmd(rx_cmd[i]), .packet_reg_or_aux(rx_aux[i]),
            .packet_data(data_out[i]), .packet_data_count(rx_count[i])
        );
    end
    task automatic check(input logic condition, input string message_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", message_text, $time);
        checks++;
    endtask
    function automatic logic [63:0] masked(input logic [63:0] value, input int len);
        logic [63:0] result_value;
        result_value = 0;
        for (int b = 0; b < len; b++) result_value[8*b +: 8] = value[8*b +: 8];
        return result_value;
    endfunction
    task automatic enqueue(input int sender, target, len, command_value,
                           input logic [63:0] payload);
        @(negedge clk);
        check(!outstanding[sender], "One expected transaction per source");
        dstn[sender] = 7'(target); cmd[sender] = 3'(command_value);
        aux[sender] = 5'h7; count[sender] = 4'(len); data_in[sender] = payload;
        valid[sender] = 1;
        expected_dest[sender] = target; expected_count[sender] = len;
        expected_cmd[sender] = command_value;
        expected_data[sender] = masked(payload, len);
        outstanding[sender] = 1;
        do @(posedge clk); while (!ready[sender]);
        @(negedge clk); valid[sender] = 0;
        // Changing live request fields must not change the queued packet.
        data_in[sender] = '0; count[sender] = 0; dstn[sender] = 0;
    endtask
    task automatic drain(input int target_count);
        int timeout_cycles;
        timeout_cycles = 0;
        while (received < target_count && timeout_cycles < 1000) begin
            @(negedge clk); timeout_cycles++;
        end
        check(received == target_count, "All transactions delivered before timeout");
    endtask
    // Independent monitor of every physical link and completed packet.
    always @(posedge clk) begin : monitor
        int token_total, source_index;
        #1ps;
        if (!rst && monitor_enabled) begin
            token_total = 0;
            for (int i = 0; i < N; i++) begin
                token_total += int'(owned[i]);
                if ((link[i].ctrl == CTRL_IDLE || link[i].ctrl == CTRL_START) &&
                    link[i].data[7]) begin
                    token_total++;
                    token_visits[i]++;
                end
                check(!malformed[i], "No malformed packet on valid ring traffic");
                if (done[i]) check(link[i].ctrl == CTRL_END, "Done matches outgoing End");
                if (complete[i]) begin
                    source_index = int'(src[i]);
                    check(source_index < N, "Source in range");
                    check(outstanding[source_index], "No duplicate or unsolicited delivery");
                    check(expected_dest[source_index] == i && rx_dstn[i] == 7'(i) &&
                          rx_count[i] == expected_count[source_index] &&
                          rx_cmd[i] == expected_cmd[source_index] && rx_aux[i] == 7 &&
                          data_out[i] === expected_data[source_index], "Packet scoreboard");
                    outstanding[source_index] = 0;
                    received++;
                end
            end
            check($countones(serial_active) <= 1, "Only one local serializer active");
            check(token_total == 1, "Exactly one token: held or on a physical link");
        end
    end
    initial begin
        int goal_count;
        for (int i = 0; i < N; i++) begin
            dstn[i] = 0; cmd[i] = 0; aux[i] = 0; data_in[i] = 0; count[i] = 0;
            outstanding[i] = 0; token_visits[i] = 0;
        end
        #1ns; rst = 1;
        #1ps; check(owned === '0, "Reset clears ownership");
        repeat (2) @(negedge clk);
        rst = 0;
        @(posedge clk); #2ps; monitor_enabled = 1;
        repeat (20) @(negedge clk);
        for (int i = 0; i < N; i++) check(token_visits[i] > 0, "Idle token visits every node");
        // Every source/destination pair, including self-addressed packets and
        // payloads longer than this four-cycle ring.
        for (int s = 0; s < N; s++) begin
            for (int d = 0; d < N; d++) begin
                for (int len = 0; len <= 8; len++) begin
                    goal_count = received + 1;
                    enqueue(s, d, len, 2, 64'h807F0025A5FF1234 ^ 64'(s*16+d));
                    drain(goal_count);
                end
            end
        end
        // Four independently queued requests contend for the same token.
        goal_count = received + N;
        fork
            enqueue(0, 3, 8, 2, 64'hFFFFFFFFFFFFFFFF);
            enqueue(1, 0, 0, 0, 0);
            enqueue(2, 1, 5, 1, 64'h123456789ABCDEF0);
            enqueue(3, 2, 8, 2, 64'h80FF80FF80FF80FF);
        join
        drain(goal_count);
        // Request/response: response producer reacts on completion and queues
        // its response during the completion grace cycle.
        goal_count = received + 2;
        fork
            enqueue(0, 2, 0, 0, 0);
            begin
                wait (complete[2]);
                enqueue(2, 0, 8, 1, 64'hFEDCBA9876543210);
            end
        join
        drain(goal_count);
        // Invalid lengths never enter the queue or consume a token.
        @(negedge clk); count[1] = 9; valid[1] = 1;
        repeat (10) begin
            @(posedge clk); #2ps;
            check(!ready[1] && !busy[1], "Invalid request rejected");
        end
        @(negedge clk); valid[1] = 0; count[1] = 0;
        repeat (20) @(negedge clk);
        // Reset in flight; reset clears queued requests and reseeds once.
        enqueue(0, 3, 8, 2, '1);
        wait (link[0].ctrl == CTRL_START);
        #1ns; rst = 1; monitor_enabled = 0;
        for (int i = 0; i < N; i++) outstanding[i] = 0;
        #1ps; check(owned === '0 && busy === '0 && complete === '0, "Reset aborts traffic");
        repeat (2) @(negedge clk);
        rst = 0;
        @(posedge clk); #2ps; monitor_enabled = 1;
        repeat (10) @(negedge clk);
        goal_count = received + 1;
        enqueue(3, 0, 8, 2, 64'h1122334455667788);
        drain(goal_count);
        repeat (20) @(negedge clk);
        check(busy === '0 && active === '0, "Ring returns to idle");
        $display("PASS: ring_node ring, %0d checks, %0d packets delivered", checks, received);
        $finish;
    end
    initial begin
        #100us;
        $fatal(1, "Ring watchdog timeout");
    end
endmodule
