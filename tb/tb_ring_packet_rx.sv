module tb_ring_packet_rx;
    timeunit 1ns;
    timeprecision 1ps;
    import ring_bus_pkg::*;
    logic clk = 0, rst = 0;
    ring_word_t ring_in;
    logic packet_active, packet_complete, packet_malformed, packet_token;
    logic [6:0] packet_dstn, packet_src;
    logic [2:0] packet_cmd;
    logic [4:0] packet_reg_or_aux;
    logic [63:0] packet_data;
    logic [3:0] packet_data_count;
    int checks = 0;
    ring_packet_rx dut (.*);
    always #2.5ns clk = ~clk;

    task automatic check(input logic condition, input string label_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", label_text, $time);
        checks++;
    endtask

    task automatic word_in(input ring_ctrl_e ctrl, input logic [7:0] data,
                           input logic active, complete, malformed);
        @(negedge clk);
        ring_in = '{ctrl: ctrl, data: data};
        @(posedge clk);
        #1ps;
        check({packet_active, packet_complete, packet_malformed} ===
              {active, complete, malformed}, "Receive status mismatch");
    endtask

    task automatic reset_rx;
        @(negedge clk);
        ring_in = '{ctrl: CTRL_IDLE, data: 0};
        #1ns;
        rst = 1;
        #1ps;
        check({packet_active, packet_complete, packet_malformed, packet_token,
               packet_dstn, packet_src, packet_cmd, packet_reg_or_aux,
               packet_data, packet_data_count} === '0, "Asynchronous reset");
        @(posedge clk);
        #1ps;
        check(!packet_active && !packet_complete && !packet_malformed,
              "Held reset");
        @(negedge clk);
        #1ns;
        rst = 0;
    endtask

    task automatic header_to_data;
        word_in(CTRL_START, 8'h85, 1, 0, 0);
        word_in(CTRL_CONTINUE, 8'h70, 1, 0, 0);
        word_in(CTRL_CONTINUE, 8'h47, 1, 0, 0);
    endtask

    initial begin
        logic [63:0] expected_data;
        logic [7:0] payload;
        ring_in = '{ctrl: CTRL_IDLE, data: 0};
        reset_rx();
        word_in(CTRL_IDLE, 8'h80, 0, 0, 0);
        word_in(CTRL_CONTINUE, 0, 0, 0, 1);
        word_in(CTRL_IDLE, 0, 0, 0, 0);
        word_in(CTRL_END, 0, 0, 0, 1);

        // All command bit patterns and lengths; framing is independent of
        // command semantics. No idle gap between successive packets.
        for (int cmd = 0; cmd < 8; cmd++) begin
            for (int length = 0; length <= 8; length++) begin
                expected_data = 0;
                word_in(CTRL_START, {1'(cmd), 7'h2D}, 1, 0, 0);
                check(packet_token === 1'(cmd) && packet_dstn === 7'h2D &&
                      packet_data === 0 && packet_data_count === 0,
                      "Start fields and buffer clear");
                word_in(CTRL_CONTINUE, 8'h7F, 1, 0, 0);
                word_in(length == 0 ? CTRL_END : CTRL_CONTINUE,
                        {3'(cmd), 5'h1B}, length != 0, length == 0, 0);
                for (int b = 0; b < length; b++) begin
                    payload = 8'hA5 ^ 8'(b * 31 + cmd);
                    expected_data[8*b +: 8] = payload;
                    word_in(b == length-1 ? CTRL_END : CTRL_CONTINUE,
                            payload, b != length-1, b == length-1, 0);
                    check(packet_data_count === 4'(b+1), "Payload byte count");
                end
                check(packet_src === 7'h7F && packet_cmd === 3'(cmd) &&
                      packet_reg_or_aux === 5'h1B &&
                      packet_data === expected_data &&
                      packet_data_count === 4'(length), "Completed packet contents");
            end
        end
        expected_data = packet_data;
        word_in(CTRL_IDLE, 0, 0, 0, 0);
        check(packet_data === expected_data, "Completed payload retained");

        // Abort at each receive stage, and restart with Start at each stage.
        for (int stage = 0; stage < 3; stage++) begin
            word_in(CTRL_START, 8'h85, 1, 0, 0);
            if (stage >= 1) word_in(CTRL_CONTINUE, 8'h70, 1, 0, 0);
            if (stage >= 2) word_in(CTRL_CONTINUE, 8'h47, 1, 0, 0);
            word_in(CTRL_IDLE, 0, 0, 0, 1);
            word_in(CTRL_IDLE, 0, 0, 0, 0);
            word_in(CTRL_START, 8'h85, 1, 0, 0);
            if (stage >= 1) word_in(CTRL_CONTINUE, 8'h70, 1, 0, 0);
            if (stage >= 2) word_in(CTRL_CONTINUE, 8'h47, 1, 0, 0);
            word_in(CTRL_START, 8'h06, 1, 0, 1);
            check(packet_dstn === 7'h06 && !packet_token && packet_data_count === 0,
                  "Replacement Start");
            word_in(CTRL_CONTINUE, 8'h71, 1, 0, 0);
            word_in(CTRL_END, 0, 0, 1, 0);
        end
        word_in(CTRL_START, 0, 1, 0, 0);
        word_in(CTRL_END, 0, 0, 0, 1);
        word_in(CTRL_START, 0, 1, 0, 0);
        word_in(CTRL_CONTINUE, 8'h80, 0, 0, 1);
        header_to_data();
        for (int b = 0; b < 7; b++) word_in(CTRL_CONTINUE, 8'(b), 1, 0, 0);
        word_in(CTRL_CONTINUE, 8'hFF, 0, 0, 1);
        word_in(CTRL_END, 8'hFF, 0, 0, 1);
        word_in(CTRL_IDLE, 0, 0, 0, 0);

        // Reset while waiting for source, command, and payload.
        for (int stage = 0; stage < 3; stage++) begin
            word_in(CTRL_START, 8'h85, 1, 0, 0);
            if (stage >= 1) word_in(CTRL_CONTINUE, 8'h70, 1, 0, 0);
            if (stage >= 2) word_in(CTRL_CONTINUE, 8'h47, 1, 0, 0);
            reset_rx();
        end
        header_to_data();
        word_in(CTRL_END, 8'hFF, 0, 1, 0);
        check(packet_data === 64'hFF && packet_data_count === 1,
              "Recovery after errors and reset");
        word_in(CTRL_IDLE, 0, 0, 0, 0);
        $display("PASS: ring_packet_rx, %0d checks", checks);
        $finish;
    end
    initial begin
        #20us;
        $fatal(1, "Receiver test timeout");
    end
    initial if ($test$plusargs("waves")) begin
        $dumpfile("tb_ring_packet_rx.vcd");
        $dumpvars(0, tb_ring_packet_rx);
    end
endmodule
