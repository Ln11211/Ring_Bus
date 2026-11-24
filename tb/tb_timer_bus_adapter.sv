module tb_timer_bus_adapter;
    timeunit 1ns;
    timeprecision 1ps;
    import ring_bus_pkg::*;
    parameter int DEPTH = 3;
    logic clk = 0, rst = 0;
    logic packet_complete = 0, packet_malformed = 0;
    logic [6:0] packet_src = 0;
    logic [2:0] packet_cmd = 0;
    logic [4:0] packet_reg_or_aux = 0;
    logic [63:0] packet_data = 0;
    logic [3:0] packet_data_count = 0;
    logic reg_valid, reg_write;
    logic [4:0] reg_addr, reg_status;
    logic [63:0] reg_wdata, reg_rdata;
    logic [7:0] reg_wstrb;
    logic tx_valid, tx_ready = 0;
    logic [6:0] tx_dstn;
    logic [2:0] tx_cmd;
    logic [4:0] tx_reg_or_aux;
    logic [63:0] tx_data;
    logic [3:0] tx_data_count;
    logic irq_ack_valid, request_rejected, response_overflow;
    logic [3:0] irq_ack_mask;
    logic [7:0] hw_write_enable = 0;
    logic [63:0] hw_next_value [0:7];
    logic [63:0] registers [0:7], model [0:7];
    int checks = 0;
    timer_bus_adapter #(.RESPONSE_DEPTH(DEPTH)) adapter (.*);
    timer_regfile regfile (.*);
    always #2.5ns clk = ~clk;
    task automatic check(input logic condition, input string description_text);
        if (condition !== 1'b1) $fatal(1, "%s at %0t", description_text, $time);
        checks++;
    endtask
    task automatic check_regs;
        for (int r = 0; r < 8; r++) check(registers[r] === model[r], "Register model");
    endtask
    task automatic issue(input logic [2:0] command_value, input int addr, len,
                         input logic [63:0] value, input logic [6:0] source_value = 7'h70);
        @(negedge clk);
        packet_complete = 1; packet_cmd = command_value;
        packet_reg_or_aux = 5'(addr); packet_data_count = 4'(len);
        packet_data = value; packet_src = source_value;
        #1ps; check_regs(); // Before accepting edge, no bus write can be visible.
        @(posedge clk); #1ps;
        @(negedge clk); packet_complete = 0;
    endtask
    task automatic response(input logic [2:0] command_value, input int status_value, len,
                            input logic [63:0] value, input logic [6:0] destination = 7'h70);
        #1ps;
        check(tx_valid && tx_cmd === command_value && tx_dstn === destination &&
              tx_reg_or_aux === 5'(status_value) && tx_data_count === 4'(len) &&
              tx_data === value, "Response contents");
        tx_ready = 1;
        @(posedge clk); #1ps;
        @(negedge clk); tx_ready = 0;
    endtask
    task automatic reset_all;
        @(negedge clk);
        packet_complete = 0; packet_malformed = 0; tx_ready = 0; hw_write_enable = 0;
        #1ns; rst = 1; #1ps;
        for (int r = 0; r < 8; r++) model[r] = 0;
        check_regs();
        check(!tx_valid && !irq_ack_valid && !response_overflow, "Reset status");
        @(negedge clk); rst = 0;
    endtask
    initial begin
        logic [63:0] value, snapshot;
        for (int r = 0; r < 8; r++) begin hw_next_value[r] = 0; model[r] = 0; end
        reset_all();
        // Every register, every contiguous partial-write length including no-op.
        for (int r = 0; r < 8; r++) begin
            issue(CMD_READ_REQ, r, 0, 0);
            response(CMD_READ_RESP, 0, 8, 0);
            for (int len = 0; len <= 8; len++) begin
                value = 64'hFEDCBA9876543210 ^ (64'h0101010101010101 * 64'(len+r));
                issue(CMD_WRITE_REQ, r, len, value);
                for (int b = 0; b < len; b++) model[r][8*b +: 8] = value[8*b +: 8];
                model[7] &= 64'hF;
                check_regs();
                response(CMD_WRITE_RESP, 0, 0, 0);
                issue(CMD_READ_REQ, r, 0, 0);
                response(CMD_READ_RESP, 0, 8, model[r]);
            end
        end
        for (int addr = 8; addr < 32; addr++) begin
            issue(CMD_WRITE_REQ, addr, 8, '1);
            check_regs(); response(CMD_WRITE_RESP, 4, 0, 0);
            issue(CMD_READ_REQ, addr, 0, 0);
            response(CMD_READ_RESP, 4, 0, 0);
        end
        // Hardware changes all lanes on the same edge as a two-byte bus write.
        @(negedge clk);
        hw_write_enable[0] = 1; hw_next_value[0] = 64'h123456789ABCDEF0;
        packet_complete = 1; packet_cmd = CMD_WRITE_REQ; packet_reg_or_aux = 0;
        packet_data = 64'hBEEF; packet_data_count = 2;
        @(posedge clk); #1ps;
        model[0] = 64'h123456789ABCBEEF;
        check_regs();
        @(negedge clk); hw_write_enable = 0; packet_complete = 0;
        response(CMD_WRITE_RESP, 0, 0, 0);
        // Snapshot remains stable under TX backpressure and later HW updates.
        issue(CMD_READ_REQ, 0, 0, 0);
        snapshot = model[0];
        for (int i = 0; i < 4; i++) begin
            hw_write_enable[0] = 1; hw_next_value[0] = 64'(i);
            @(posedge clk); #1ps; model[0] = 64'(i);
            check(tx_valid && tx_data === snapshot, "Read snapshot under backpressure");
            @(negedge clk);
        end
        hw_write_enable = 0;
        response(CMD_READ_RESP, 0, 8, snapshot);
        // FIFO full, visible overflow, no unacknowledgeable write committed.
        for (int i = 0; i < DEPTH; i++)
            issue(CMD_READ_REQ, 0, 0, 0, 7'h70 + 7'(i));
        issue(CMD_WRITE_REQ, 0, 8, '1);
        check(response_overflow && request_rejected, "Overflow reported");
        check_regs();
        // Full FIFO can accept a new request when the oldest response pops.
        @(negedge clk);
        check(tx_dstn === 7'h70, "Oldest response before simultaneous push/pop");
        tx_ready = 1; packet_complete = 1; packet_cmd = CMD_WRITE_REQ;
        packet_reg_or_aux = 1; packet_data = 64'h55; packet_data_count = 1; packet_src = 7'h7E;
        @(posedge clk); #1ps;
        model[1][7:0] = 8'h55;
        check(!request_rejected, "Full FIFO replacement accepted"); check_regs();
        @(negedge clk); tx_ready = 0; packet_complete = 0;
        for (int i = 1; i < DEPTH; i++)
            response(CMD_READ_RESP, 0, 8, model[0], 7'h70 + 7'(i));
        response(CMD_WRITE_RESP, 0, 0, 0, 7'h7E);
        check(!tx_valid, "FIFO drained");
        reset_all();
        // Unsupported lengths/commands do not modify registers or invent errors.
        issue(CMD_READ_REQ, 0, 1, 0);
        check(request_rejected && !tx_valid, "Read with payload rejected");
        issue(CMD_WRITE_REQ, 0, 9, '1);
        check(request_rejected && !tx_valid, "Oversized write rejected"); check_regs();
        issue(3'd6, 0, 0, 0);
        check(request_rejected && !tx_valid, "Reserved command rejected");
        packet_malformed = 1;
        issue(CMD_WRITE_REQ, 0, 8, '1);
        packet_malformed = 0;
        check(!tx_valid, "Malformed packet ignored"); check_regs();
        issue(CMD_INTR_RESP, 5'hB, 0, 0);
        check(irq_ack_valid && irq_ack_mask === 4'hB && !tx_valid, "Interrupt acknowledgement");
        @(posedge clk); #1ps; check(!irq_ack_valid, "Acknowledgement is a pulse");
        issue(CMD_WRITE_RESP, 0, 0, 0);
        check(!tx_valid && !reg_valid, "Responses do not trigger responses");
        issue(CMD_READ_REQ, 0, 0, 0);
        reset_all();
        check(!tx_valid, "Reset discards queued response");
        $display("PASS: timer bus adapter/regfile depth %0d, %0d checks", DEPTH, checks);
        $finish;
    end
    initial begin #100us; $fatal(1, "Adapter watchdog"); end
endmodule
