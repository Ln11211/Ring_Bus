module tb_ring_router;
    timeunit 1ns; timeprecision 1ps;
    import ring_bus_pkg::*;
    logic clk = 0, rst = 0;
    ring_word_t lower_ring_in, lower_ring_out, upper_ring_in, upper_ring_out;
    logic routing_error;
    int checks = 0;
    ring_router #(.REGION_ADDR(7'h14), .REGION_MASK(7'h7C)) dut (
        .runtime_region_addr(7'h00), .*);
    always #2.5ns clk = ~clk;
    task automatic check(input logic condition, input string message_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", message_text, $time);
        checks++;
    endtask
    task automatic send(input ring_word_t low_word, up_word, expected_low, expected_up);
        ring_word_t old_low, old_up;
        @(negedge clk); old_low = lower_ring_out; old_up = upper_ring_out;
        lower_ring_in = low_word; upper_ring_in = up_word;
        #1ps; check(lower_ring_out === old_low && upper_ring_out === old_up, "Registered router outputs");
        @(posedge clk); #1ps;
        check(lower_ring_out === expected_low && upper_ring_out === expected_up, "Router destination");
    endtask
    initial begin
        ring_word_t idle_word, word_value;
        bit local_address;
        idle_word = '{ctrl: CTRL_IDLE, data: 0};
        lower_ring_in = idle_word; upper_ring_in = idle_word;
        #1ns; rst = 1; #1ps;
        check(lower_ring_out === idle_word && upper_ring_out === idle_word, "Async reset");
        @(negedge clk); rst = 0;
        for (int d = 0; d < 128; d++) begin
            local_address = (d >= 'h14 && d <= 'h17);
            for (int side = 0; side < 2; side++) begin
                for (int b = 0; b < 11; b++) begin
                    if (b == 0) word_value = '{ctrl: CTRL_START, data: {1'b1, 7'(d)}};
                    else word_value = '{ctrl: b == 10 ? CTRL_END : CTRL_CONTINUE,
                                        data: 8'(b*23)};
                    send(side == 0 ? word_value : idle_word,
                         side == 1 ? word_value : idle_word,
                         local_address ? word_value : idle_word,
                         local_address ? idle_word : word_value);
                end
            end
        end
        word_value = '{ctrl: CTRL_IDLE, data: 8'h80};
        send(word_value, idle_word, idle_word, word_value);
        send(idle_word, word_value, word_value, idle_word);
        check(!routing_error, "No routing conflict for valid traffic");
        // Returning idle token and an upper-ring packet both claim the upper
        // output. Preserve the packet Start, with the token attached once.
        send('{ctrl: CTRL_IDLE, data: 8'h80},
             '{ctrl: CTRL_START, data: 8'h30},
             idle_word, '{ctrl: CTRL_START, data: 8'hB0});
        send(idle_word, '{ctrl: CTRL_CONTINUE, data: 8'h00},
             idle_word, '{ctrl: CTRL_CONTINUE, data: 8'h00});
        send(idle_word, '{ctrl: CTRL_END, data: 8'h60},
             idle_word, '{ctrl: CTRL_END, data: 8'h60});
        check(!routing_error, "Idle-token/Start collision is resolved");
        // A returning token can also meet the tail of a passing packet.
        // The End must pass before the token is released on an idle cycle.
        send('{ctrl: CTRL_IDLE, data: 8'h80},
             '{ctrl: CTRL_END, data: 8'h07},
             idle_word, '{ctrl: CTRL_END, data: 8'h07});
        send(idle_word, idle_word,
             idle_word, '{ctrl: CTRL_IDLE, data: 8'h80});
        check(!routing_error, "Idle-token/End collision is resolved");
        // Invalid concurrent headers claiming the same output flag a fault.
        send('{ctrl: CTRL_START, data: 8'h14}, '{ctrl: CTRL_START, data: 8'h15},
             '{ctrl: CTRL_START, data: 8'h14}, idle_word);
        check(routing_error, "Conflicting inputs reported");
        $display("PASS: ring router, %0d checks", checks); $finish;
    end
    initial begin #100us; $fatal(1, "Router timeout"); end
endmodule
