module tb_timer_core;
    timeunit 1ns; timeprecision 1ps;
    logic clk = 0, rst = 0;
    always #2.5ns clk = ~clk;
    logic [47:0] accumulator = 0, phase_increment = 0, accumulator_next;
    logic enable = 0, stop_on_overflow = 0, enable_next, overflow;
    timer_prescaler prescaler (.*);
    logic [48:0] high_threshold = 0, low_threshold = 0;
    logic pulse_state = 0, pulse_next, rise_event;
    timer_pulse_gen pulse_gen (.*);
    logic ce = 0, prescaler_overflow = 0;
    logic [47:0] counter = 0, counter_next;
    logic [2:0] mode = 0;
    logic sign_change;
    timer_event_counter event_counter (.*);
    logic [3:0] pending, events = 0, sw_value = 0, ack_mask = 0;
    logic sw_write = 0, ack_valid = 0, request_ready = 0;
    logic [3:0] pending_next, request_mask;
    logic request_valid, outstanding;
    timer_interrupts interrupts (.*);
    always_ff @(posedge clk or posedge rst)
        if (rst) pending <= 0; else pending <= pending_next;
    int checks = 0;
    task automatic check(input logic condition, input string message_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", message_text, $time);
        checks++;
    endtask
    task automatic step;
        @(posedge clk); #1ps; @(negedge clk);
    endtask
    initial begin
        logic [48:0] expected;
        logic previous_ce, inc;
        #1ns; rst = 1; #1ps;
        check(!outstanding && pending === 0, "IRQ asynchronous reset");
        @(negedge clk); rst = 0;
        // Deterministic arithmetic boundaries and a broad operand sweep.
        for (int e = 0; e < 2; e++) begin
            for (int stop = 0; stop < 2; stop++) begin
                for (int n = 0; n < 128; n++) begin
                    accumulator = 48'hFFFFFFFFFFFF - 48'(n);
                    phase_increment = 48'(2*n+1); enable = 1'(e); stop_on_overflow = 1'(stop);
                    expected = {1'b0, accumulator} + {1'b0, phase_increment};
                    #1ps;
                    check(accumulator_next === (e ? expected[47:0] : accumulator), "Accumulator arithmetic");
                    check(overflow === (e && expected[48]), "Overflow carry");
                    check(enable_next === (e && !(stop && expected[48])), "One-shot enable");
                end
            end
        end
        accumulator = 10; high_threshold = 10; low_threshold = 9; pulse_state = 0;
        #1ps; check(pulse_next && rise_event, "Pulse rises inside range");
        pulse_state = 1; #1ps; check(pulse_next && !rise_event, "No repeated rising event");
        low_threshold = 10; #1ps; check(!pulse_next, "Strict lower bound");
        low_threshold = 9; high_threshold = 9;
        #1ps; check(!pulse_next, "Inclusive upper bound exceeded");
        high_threshold = 49'h1000000000000; low_threshold = 49'h1000000000000;
        #1ps; check(!pulse_next, "49-bit thresholds compared without truncation");
        // All counter modes and both CE levels/edges; previous CE follows clocks.
        previous_ce = 0;
        for (int m = 0; m < 8; m++) begin
            for (int n = 0; n < 8; n++) begin
                @(negedge clk);
                mode = 3'(m); ce = 1'((n/2)%2);
                counter = (n%2) ? 48'hFFFFFFFFFFFF : 48'h7FFFFFFFFFFF;
                prescaler_overflow = 1'(n%2);
                case (m)
                    1: inc = prescaler_overflow && ce;
                    2: inc = prescaler_overflow && !ce;
                    3: inc = ce && !previous_ce;
                    4: inc = !ce && previous_ce;
                    default: inc = 0;
                endcase
                #1ps; expected = {1'b0, counter} + 49'(inc);
                check(counter_next === expected[47:0], "Counter mode");
                check(sign_change === (counter[47] ^ expected[47]), "Counter sign transition");
                @(posedge clk); #1ps; previous_ce = ce;
            end
        end
        @(negedge clk);
        events = 4'h1; step(); events = 0;
        check(pending == 1 && request_valid && request_mask == 1, "Sticky event requests IRQ");
        request_ready = 1; step(); request_ready = 0;
        check(outstanding && !request_valid, "One outstanding interrupt");
        events = 4'h5; step(); events = 0;
        check(pending == 5 && !request_valid, "Events retained while outstanding");
        ack_mask = 1; ack_valid = 1; step(); ack_valid = 0;
        check(pending == 5 && !outstanding && request_valid, "Repeated cause survives ACK");
        request_ready = 1; step(); request_ready = 0;
        ack_mask = 5; ack_valid = 1; step(); ack_valid = 0;
        check(pending == 0 && !outstanding && !request_valid, "ACK clears serviced causes");
        sw_write = 1; sw_value = 8; step(); sw_write = 0;
        check(pending == 8 && request_valid, "Software-set IRQ");
        sw_write = 1; sw_value = 0; events = 2; step(); sw_write = 0; events = 0;
        check(pending == 2, "Hardware set wins software clear");
        request_ready = 1; step(); request_ready = 0;
        ack_valid = 1; ack_mask = 2; events = 2; step(); ack_valid = 0; events = 0;
        check(pending == 2 && request_valid, "Hardware set wins simultaneous ACK");
        $display("PASS: timer core, %0d checks", checks); $finish;
    end
    initial begin #20us; $fatal(1, "Core timeout"); end
endmodule
