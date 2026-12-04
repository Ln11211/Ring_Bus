module tb_ring_node;
    timeunit 1ns;
    timeprecision 1ps;
    import ring_bus_pkg::*;
    logic clk = 0, rst = 0;
    ring_word_t ring_in, ring_out;
    logic packet_active, packet_complete, packet_malformed, packet_token;
    logic [6:0] packet_dstn, packet_src;
    logic [2:0] packet_cmd;
    logic [4:0] packet_reg_or_aux;
    logic [63:0] packet_data;
    logic [3:0] packet_data_count;
    logic tx_valid = 0;
    logic tx_ready, tx_busy, tx_done, token_owned;
    logic [6:0] tx_dstn = 0;
    logic [2:0] tx_cmd = 0;
    logic [4:0] tx_reg_or_aux = 0;
    logic [63:0] tx_data = 0;
    logic [3:0] tx_data_count = 0;
    int checks = 0;
    ring_node #(.DEVICE_ADDR(7'h25)) dut (
        .runtime_addr(7'h00),
        .*
    );
    always #2.5ns clk = ~clk;

    task automatic check(input logic condition, input string label_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", label_text, $time);
        checks++;
    endtask

    task automatic send_word(input ring_ctrl_e ctrl, input logic [7:0] data,
                             input logic consumed, active, complete, malformed);
        ring_word_t old_output;
        @(negedge clk);
        old_output = ring_out;
        ring_in = '{ctrl: ctrl, data: data};
        #1ps;
        check(ring_out === old_output, "Registered output holds between edges");
        @(posedge clk); #1ps;
        if (consumed) check(ring_out === 10'b0, "Local word replaced with Idle");
        else check(ring_out === {ctrl, data}, "Nonlocal word forwarded unchanged");
        check({packet_active, packet_complete, packet_malformed} ===
              {active, complete, malformed}, "Local RX status");
    endtask

    task automatic reset_node;
        @(negedge clk);
        ring_in = '{ctrl: CTRL_IDLE, data: 0};
        #1ns; rst = 1;
        #1ps;
        check(ring_out === 10'b0 &&
              {packet_active, packet_complete, packet_malformed, packet_token,
               packet_dstn, packet_src, packet_cmd, packet_reg_or_aux,
               packet_data, packet_data_count} === '0, "Asynchronous reset");
        @(posedge clk); #1ps;
        check(ring_out === 10'b0 && !packet_active, "Held reset");
        @(negedge clk); #1ns; rst = 0;
    endtask

    initial begin
        logic [63:0] payload, expected;
        bit token_released;
        payload = 64'h80FF0025A55A1234;
        ring_in = '{ctrl: CTRL_IDLE, data: 0};
        reset_node();
        send_word(CTRL_IDLE, 8'h80, 0, 0, 0, 0);
        send_word(CTRL_IDLE, 0, 0, 0, 0, 0);
        // All seven destination bits matter; source matching must not consume.
        for (int dest = 0; dest < 128; dest++) begin
            send_word(CTRL_START, {1'b0, 7'(dest)}, dest == 'h25, dest == 'h25, 0, 0);
            send_word(CTRL_CONTINUE, 8'h25, dest == 'h25, dest == 'h25, 0, 0);
            send_word(CTRL_END, 8'h07, dest == 'h25, 0, dest == 'h25, 0);
        end
        // Back-to-back local/remote payload packets; nonlocal data can be
        // longer than the local receiver buffer and must still pass unchanged.
        for (int local_packet = 0; local_packet < 2; local_packet++) begin
            for (int length = 0; length <= (local_packet ? 8 : 12); length++) begin
                expected = 0;
                send_word(CTRL_START, local_packet ? 8'h25 : 8'h26,
                          local_packet, local_packet, 0, 0);
                send_word(CTRL_CONTINUE, 8'h70, local_packet, local_packet, 0, 0);
                send_word(length == 0 ? CTRL_END : CTRL_CONTINUE, 8'h47,
                          local_packet, local_packet && length != 0,
                          local_packet && length == 0, 0);
                for (int b = 0; b < length; b++) begin
                    if (b < 8) expected[8*b +: 8] = payload[8*b +: 8];
                    send_word(b == length-1 ? CTRL_END : CTRL_CONTINUE,
                              payload[8*(b%8) +: 8], local_packet,
                              local_packet && b != length-1,
                              local_packet && b == length-1, 0);
                end
                if (local_packet)
                    check(packet_dstn === 7'h25 && packet_src === 7'h70 &&
                          packet_cmd === 3'd2 && packet_reg_or_aux === 5'd7 &&
                          !packet_token && packet_data_count === 4'(length) &&
                          packet_data === expected, "Local decoded fields");
            end
        end
        // Local packet interrupted by nonlocal Start: forward new header,
        // abort old reception, and do not report nonlocal completion.
        send_word(CTRL_START, 8'h25, 1, 1, 0, 0);
        send_word(CTRL_START, 8'h26, 0, 0, 0, 1);
        send_word(CTRL_CONTINUE, 8'h25, 0, 0, 0, 0);
        send_word(CTRL_END, 0, 0, 0, 0, 0);
        // Nonlocal-to-local and local-to-local replacement Starts.
        send_word(CTRL_START, 8'h26, 0, 0, 0, 0);
        send_word(CTRL_START, 8'h25, 1, 1, 0, 0);
        send_word(CTRL_START, 8'h25, 1, 1, 0, 1);
        send_word(CTRL_CONTINUE, 8'h70, 1, 1, 0, 0);
        send_word(CTRL_END, 0, 1, 0, 1, 0);
        // Receiver abort must not leak the rest of a local packet downstream.
        send_word(CTRL_START, 8'h25, 1, 1, 0, 0);
        send_word(CTRL_CONTINUE, 8'h80, 1, 0, 0, 1);
        send_word(CTRL_CONTINUE, 8'h47, 1, 0, 0, 1);
        send_word(CTRL_END, 8'hFF, 1, 0, 0, 1);
        send_word(CTRL_IDLE, 8'h80, 0, 0, 0, 0);
        // Overflow is consumed through End, then normal forwarding resumes.
        send_word(CTRL_START, 8'h25, 1, 1, 0, 0);
        send_word(CTRL_CONTINUE, 8'h70, 1, 1, 0, 0);
        send_word(CTRL_CONTINUE, 8'h47, 1, 1, 0, 0);
        for (int b = 0; b < 7; b++) send_word(CTRL_CONTINUE, 8'(b), 1, 1, 0, 0);
        send_word(CTRL_CONTINUE, 8'hFF, 1, 0, 0, 1);
        send_word(CTRL_END, 8'hFF, 1, 0, 0, 1);
        send_word(CTRL_IDLE, 8'h80, 0, 0, 0, 0);
        send_word(CTRL_START, 8'h25, 1, 1, 0, 0);
        send_word(CTRL_IDLE, 0, 1, 0, 0, 1);
        send_word(CTRL_IDLE, 8'h80, 0, 0, 0, 0);
        // Reset discards routing ownership as well as receiver state.
        send_word(CTRL_START, 8'h25, 1, 1, 0, 0);
        reset_node();
        send_word(CTRL_CONTINUE, 8'hFF, 0, 0, 0, 0);
        send_word(CTRL_START, 8'h25, 1, 1, 0, 0);
        send_word(CTRL_CONTINUE, 8'h70, 1, 1, 0, 0);
        send_word(CTRL_END, 0, 1, 0, 1, 0);
        send_word(CTRL_IDLE, 0, 0, 0, 0, 0);
        // Capture a local packet token and release only after its End.
        send_word(CTRL_START, 8'hA5, 1, 1, 0, 0);
        check(token_owned, "Local Start captures token");
        send_word(CTRL_CONTINUE, 8'h70, 1, 1, 0, 0);
        send_word(CTRL_END, 0, 1, 0, 1, 0);
        check(token_owned, "Token retained until packet completion");
        send_word(CTRL_IDLE, 0, 0, 0, 0, 0);
        @(negedge clk); ring_in = '{ctrl: CTRL_IDLE, data: 0};
        token_released = 0;
        for (int cycle = 0; cycle < 6; cycle++) begin
            @(posedge clk); #1ps;
            if (ring_out === {CTRL_IDLE, 8'h80}) begin
                check(!token_released && !token_owned,
                      "Unused token released exactly once");
                token_released = 1;
                break;
            end
            check(token_owned, "Token held during response window");
        end
        check(token_released, "Unused token released within response window");
        send_word(CTRL_IDLE, 0, 0, 0, 0, 0);

        // A queued request can capture a token from a nonlocal packet.
        @(negedge clk);
        tx_valid = 1; tx_dstn = 7'h26; tx_cmd = 2;
        tx_reg_or_aux = 3; tx_data = 64'hABCD; tx_data_count = 2;
        @(posedge clk); #1ps;
        check(tx_busy && !tx_ready, "Request queued without token");
        @(negedge clk);
        tx_valid = 0;
        ring_in = '{ctrl: CTRL_START, data: 8'hA6};
        @(posedge clk); #1ps;
        check(ring_out === {CTRL_START, 8'h26} && token_owned,
              "Capture token but forward nonlocal Start with token cleared");
        send_word(CTRL_CONTINUE, 8'h70, 0, 0, 0, 0);
        send_word(CTRL_CONTINUE, 8'h40, 0, 0, 0, 0);
        send_word(CTRL_END, 8'hFF, 0, 0, 0, 0);
        check(token_owned, "No transmission before forwarded End");
        send_word(CTRL_IDLE, 0, 0, 0, 0, 0);
        // TX starts after the forwarding boundary; source must be local.
        for (int b = 0; b < 5; b++) begin
            @(posedge clk); #1ps;
            case (b)
                0: check(ring_out === {CTRL_START, 8'hA6} && !token_owned, "TX transfers token");
                1: check(ring_out === {CTRL_CONTINUE, 8'h25}, "Local source encoded");
                2: check(ring_out === {CTRL_CONTINUE, 8'h43}, "Command encoded");
                3: check(ring_out === {CTRL_CONTINUE, 8'hCD}, "First payload byte");
                4: check(ring_out === {CTRL_END, 8'hAB} && tx_done, "Final payload and done");
            endcase
            if (b == 0) begin
                @(negedge clk);
                tx_valid = 1; tx_dstn = 7'h27; tx_cmd = 0;
                tx_reg_or_aux = 4; tx_data_count = 0;
            end
            if (b == 1) begin
                check(!tx_ready, "Second request buffered while first serializes");
                @(negedge clk); tx_valid = 0; tx_dstn = 0;
            end
        end
        @(posedge clk); #1ps;
        check(ring_out === 10'b0 && !tx_done && tx_busy,
              "Second request waits without creating a token");
        send_word(CTRL_IDLE, 8'h80, 1, 0, 0, 0);
        check(token_owned, "Idle token captured for queued second request");
        send_word(CTRL_IDLE, 0, 0, 0, 0, 0);
        @(posedge clk); #1ps;
        check(ring_out === {CTRL_START, 8'hA7}, "Buffered destination preserved");
        @(posedge clk); #1ps;
        check(ring_out === {CTRL_CONTINUE, 8'h25}, "Second source encoded");
        @(posedge clk); #1ps;
        check(ring_out === {CTRL_END, 8'h04} && tx_done, "Second request finishes");
        @(posedge clk); #1ps;
        check(!tx_busy && !tx_done && ring_out === 10'b0, "Queue drained");
        $display("PASS: ring_node forwarding, %0d checks", checks);
        $finish;
    end
    initial begin
        #20us;
        $fatal(1, "Node test timeout");
    end
endmodule
