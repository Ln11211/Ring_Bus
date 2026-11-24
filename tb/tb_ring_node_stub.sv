module tb_ring_node_stub;
    timeunit 1ns;
    timeprecision 1ps;

    import ring_bus_pkg::*;

    logic clk = 1'b0;
    logic rst = 1'b0;
    ring_word_t ring_in;
    ring_word_t ring_out;
    int checks = 0;

    ring_node_stub dut (
        .clk(clk), .rst(rst), .ring_in(ring_in), .ring_out(ring_out)
    );

    always #2.5ns clk = ~clk;

    task automatic check_output(input ring_word_t expected, input string check_name);
        if (ring_out !== expected)
            $fatal(1, "%s at %0t: expected %03h, got %03h",
                   check_name, $time, expected, ring_out);
        checks++;
    endtask

    // Drive off the sampling edge, then check after the NBA updates.
    task automatic forward_word(input ring_word_t word_value);
        ring_word_t previous;
        @(negedge clk);
        previous = ring_out;
        ring_in = word_value;
        #1ps;
        check_output(previous, "Output holds after input changes");
        @(posedge clk);
        #1ps;
        check_output(word_value, "Registered forwarding");
    endtask

    initial begin : stimulus
        ring_word_t idle_word;
        idle_word = '{ctrl: CTRL_IDLE, data: 8'h00};
        ring_in = '{ctrl: CTRL_END, data: 8'hFF};

        // Assert reset before the first clock edge.
        #1ns;
        rst = 1'b1;
        #1ps;
        check_output(idle_word, "Initial asynchronous reset");
        repeat (2) begin
            @(posedge clk);
            #1ps;
            check_output(idle_word, "Reset held across clock edge");
        end

        @(negedge clk);
        #1ns;
        rst = 1'b0;
        #1ps;
        check_output(idle_word, "Reset release does not clock data");
        @(posedge clk);
        #1ps;
        check_output(ring_in, "First capture after reset");

        // Exhaust all 1,024 link words, including high data bits.
        // This stub forwards raw words; packet validity is not its job.
        for (int ctrl = 0; ctrl < 4; ctrl++) begin
            for (int data_byte = 0; data_byte < 256; data_byte++) begin
                forward_word('{ctrl: ring_ctrl_e'(ctrl), data: 8'(data_byte)});
            end
        end

        // Reset a nonzero output between edges to distinguish async reset
        // from a synchronous implementation.
        @(negedge clk);
        #1ns;
        rst = 1'b1;
        #1ps;
        check_output(idle_word, "Asynchronous reset during operation");
        ring_in = '{ctrl: CTRL_START, data: 8'hA5};
        @(posedge clk);
        #1ps;
        check_output(idle_word, "Reset overrides nonzero input");
        @(negedge clk);
        #1ns;
        rst = 1'b0;
        #1ps;
        check_output(idle_word, "Output holds on reset release");
        @(posedge clk);
        #1ps;
        check_output(ring_in, "Forwarding resumes after reset");

        $display("PASS: ring_node_stub, %0d checks; all 1024 link words tested", checks);
        $finish;
    end

    initial begin : watchdog
        #10us;
        $fatal(1, "Timeout waiting for test completion");
    end

    initial begin : optional_waveforms
        if ($test$plusargs("waves")) begin
            $dumpfile("tb_ring_node_stub.vcd");
            $dumpvars(0, tb_ring_node_stub);
        end
    end
endmodule
