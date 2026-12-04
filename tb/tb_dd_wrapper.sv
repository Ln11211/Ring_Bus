`timescale 1ns/1ps

interface RBUS();
    logic [1:0] Cmd;
    logic [7:0] Data;
    modport rin(input Cmd, Data);
    modport rout(output Cmd, Data);
endinterface

interface PPINS();
    logic P1, P2, CE;
    modport ppdevo(output P1, P2);
    modport ppdevi(input CE);
endinterface

interface CLKRESET();
    logic clk, reset;
    modport clkresi(input clk, reset);
endinterface

`include "dd.sv"

module tb_dd_wrapper;
    import ring_bus_pkg::*;
    CLKRESET cr();
    RBUS ring_in(), middle0(), middle1(), middle2(), ring_out();
    PPINS pins0(), pins1(), pins2(), pins3();
    dd node0(cr.clkresi, ring_in.rin, middle0.rout, 7'h00,
             pins0.ppdevo, pins0.ppdevi);
    dd node1(cr.clkresi, middle0.rin, middle1.rout, 7'h01,
             pins1.ppdevo, pins1.ppdevi);
    dd node2(cr.clkresi, middle1.rin, middle2.rout, 7'h02,
             pins2.ppdevo, pins2.ppdevi);
    dd node3(cr.clkresi, middle2.rin, ring_out.rout, 7'h03,
             pins3.ppdevo, pins3.ppdevi);

    always #2.5 cr.clk = ~cr.clk;

    task automatic drive(input logic [1:0] cmd, input logic [7:0] data);
        @(negedge cr.clk);
        ring_in.Cmd = cmd;
        ring_in.Data = data;
    endtask

    initial begin
        bit found;
        cr.clk = 0;
        cr.reset = 1;
        ring_in.Cmd = CTRL_IDLE;
        ring_in.Data = 0;
        pins0.CE = 0;
        pins1.CE = 0;
        pins2.CE = 0;
        pins3.CE = 0;
        repeat (2) @(negedge cr.clk);
        cr.reset = 0;
        repeat (4) @(negedge cr.clk);
        if (pins0.P1 !== 0 || pins0.P2 !== 0 ||
            pins1.P1 !== 0 || pins1.P2 !== 0 ||
            pins2.P1 !== 0 || pins2.P2 !== 0 ||
            pins3.P1 !== 0 || pins3.P2 !== 0)
            $fatal(1, "Pulse pins not mapped to the addressed timers");

        // A token-bearing read for address 3 must pass the first three
        // timers and return with source address 3.
        drive(CTRL_START, 8'h83);
        drive(CTRL_CONTINUE, 8'h30);
        drive(CTRL_END, 8'h01);
        drive(CTRL_IDLE, 8'h00);

        found = 0;
        for (int wait_cycles = 0; wait_cycles < 40; wait_cycles++) begin
            @(posedge cr.clk); #1ps;
            if (ring_out.Cmd == CTRL_START && ring_out.Data == 8'hB0) begin
                found = 1;
                break;
            end
        end
        if (!found) $fatal(1, "No response from address 3");

        for (int byte_index = 0; byte_index < 10; byte_index++) begin
            @(posedge cr.clk); #1ps;
            if (byte_index == 0) begin
                if (ring_out.Cmd !== CTRL_CONTINUE || ring_out.Data !== 8'h03)
                    $fatal(1, "Response source is not address 3");
            end else if (byte_index == 1) begin
                if (ring_out.Cmd !== CTRL_CONTINUE || ring_out.Data !== 8'h20)
                    $fatal(1, "Response is not a successful read");
            end else if (byte_index == 9) begin
                if (ring_out.Cmd !== CTRL_END || ring_out.Data !== 8'h00)
                    $fatal(1, "Read response did not end correctly");
            end else if (ring_out.Cmd !== CTRL_CONTINUE || ring_out.Data !== 8'h00)
                $fatal(1, "Unexpected read payload byte");
        end
        $display("PASS: four dd wrappers route and respond from address 3");
        $finish;
    end
endmodule
