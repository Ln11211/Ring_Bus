module tb_ring_packet_tx;
    timeunit 1ns;
    timeprecision 1ps;
    import ring_bus_pkg::*;
    logic clk = 0, rst = 0;
    logic tx_start = 0, tx_token = 0;
    logic [6:0] tx_dstn = 0, tx_src = 0;
    logic [2:0] tx_cmd = 0;
    logic [4:0] tx_reg_or_aux = 0;
    logic [63:0] tx_data = 0;
    logic [3:0] tx_data_count = 0;
    ring_word_t tx_word;
    logic tx_busy, tx_done;
    logic packet_active, packet_complete, packet_malformed, packet_token;
    logic [6:0] packet_dstn, packet_src;
    logic [2:0] packet_cmd;
    logic [4:0] packet_reg_or_aux;
    logic [63:0] packet_data;
    logic [3:0] packet_data_count;
    int checks = 0;
    ring_packet_tx dut (.*);
    ring_packet_rx receiver (.ring_in(tx_word), .*);
    always #2.5ns clk = ~clk;

    task automatic check(input logic condition, input string label_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", label_text, $time);
        checks++;
    endtask

    task automatic reset_tx;
        @(negedge clk);
        tx_start = 0;
        #1ns; rst = 1;
        #1ps;
        check(tx_word === 10'b0 && !tx_busy && !tx_done, "Asynchronous reset");
        @(posedge clk); #1ps;
        check(tx_word === 10'b0 && !tx_busy && !tx_done, "Held reset");
        @(negedge clk); #1ns; rst = 0;
    endtask

    task automatic launch(input int length, command_value);
        @(negedge clk);
        tx_start = 1;
        tx_token = 1'(command_value);
        tx_dstn = 7'h2D;
        tx_src = 7'h70;
        tx_cmd = 3'(command_value);
        tx_reg_or_aux = 5'h17;
        tx_data = 64'h807F00FFA51234FE;
        tx_data_count = 4'(length);
        @(posedge clk); #1ps;
        check(tx_busy && !tx_done, "Request accepted");
    endtask

    // Verify the word before the sampling edge, then check the receiver after it.
    task automatic sample_word(input ring_ctrl_e ctrl, input logic [7:0] data,
                               input logic last_word);
        @(negedge clk);
        check(tx_word === {ctrl, data} && tx_busy && !tx_done, "Serialized word");
        // Try to overwrite the packet with another valid request while busy.
        tx_start = 1;
        tx_token = 0; tx_dstn = 0; tx_src = 0;
        tx_cmd = 0; tx_reg_or_aux = 0; tx_data = 0; tx_data_count = 0;
        @(posedge clk); #1ps;
        check(!packet_malformed, "Loopback framing");
        check(packet_complete === last_word, "Loopback completion timing");
        if (last_word)
            check(tx_done && !tx_busy && tx_word === 10'b0, "End sampled, done asserted");
        else
            check(!tx_done && tx_busy, "Transmission continues");
    endtask

    initial begin
        logic [63:0] expected;
        logic [63:0] payload;
        payload = 64'h807F00FFA51234FE;
        reset_tx();
        // No artificial idle cycles between finishing one request and
        // accepting the next on the following edge.
        for (int command_value = 0; command_value < 8; command_value++) begin
            for (int length = 0; length <= 8; length++) begin
                expected = 0;
                launch(length, command_value);
                sample_word(CTRL_START, {1'(command_value), 7'h2D}, 0);
                sample_word(CTRL_CONTINUE, 8'h70, 0);
                sample_word(length == 0 ? CTRL_END : CTRL_CONTINUE,
                            {3'(command_value), 5'h17}, length == 0);
                for (int b = 0; b < length; b++) begin
                    expected[8*b +: 8] = payload[8*b +: 8];
                    sample_word(b == length-1 ? CTRL_END : CTRL_CONTINUE,
                                payload[8*b +: 8], b == length-1);
                end
                check(packet_token === 1'(command_value) && packet_dstn === 7'h2D &&
                      packet_src === 7'h70 && packet_cmd === 3'(command_value) &&
                      packet_reg_or_aux === 5'h17 && packet_data === expected &&
                      packet_data_count === 4'(length), "Loopback fields");
            end
        end
        @(negedge clk); tx_start = 0;
        @(posedge clk); #1ps;
        check(!tx_done && !tx_busy && !packet_complete, "Completion pulses clear");
        for (int length = 9; length < 16; length++) begin
            @(negedge clk); tx_start = 1; tx_data_count = 4'(length);
            @(posedge clk); #1ps;
            check(!tx_busy && !tx_done && tx_word === 10'b0, "Invalid count rejected");
        end
        // Abort during every transmitting state, including final payload byte.
        for (int phase = 0; phase < 11; phase++) begin
            reset_tx();
            launch(8, 2);
            @(negedge clk); tx_start = 0;
            repeat (phase) begin @(posedge clk); #1ps; end
            reset_tx();
            check(!packet_complete && !packet_active, "Reset aborts loopback packet");
        end
        launch(1, 4);
        sample_word(CTRL_START, 8'h2D, 0);
        sample_word(CTRL_CONTINUE, 8'h70, 0);
        sample_word(CTRL_CONTINUE, 8'h97, 0);
        sample_word(CTRL_END, 8'hFE, 1);
        @(negedge clk); tx_start = 0;
        @(posedge clk); #1ps;
        check(!tx_done && !tx_busy, "Recovery after reset");
        $display("PASS: ring_packet_tx, %0d checks", checks);
        $finish;
    end
    initial begin
        #20us;
        $fatal(1, "TX test timeout");
    end
endmodule
