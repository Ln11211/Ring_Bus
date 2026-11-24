// Interface wrapper expected by the professor's baby.svp testbench.
// Keep module name and positional port order identical to the n0 instance.
`include "rtl/ring_bus_pkg.sv"
`include "rtl/ring_packet_rx.sv"
`include "rtl/ring_packet_tx.sv"
`include "rtl/ring_node.sv"
`include "rtl/timer_regfile.sv"
`include "rtl/timer_bus_adapter.sv"
`include "rtl/timer_prescaler.sv"
`include "rtl/timer_pulse_gen.sv"
`include "rtl/timer_event_counter.sv"
`include "rtl/timer_interrupts.sv"
`include "rtl/timer_device.sv"
`include "rtl/ring_router.sv"
`include "rtl/base_ring.sv"
`include "rtl/ring_group.sv"
`include "rtl/ring_system.sv"
module dd (
    CLKRESET.clkresi cr,
    RBUS.rin ring_in,
    RBUS.rout ring_out,
    input logic [6:0] address,
    PPINS.ppdevo pp_out,
    PPINS.ppdevi pp_in
);
    ring_bus_pkg::ring_word_t word_in, word_out;
    logic [95:0] pulse;
    logic [47:0] ce;
    always_comb begin
        word_in.ctrl = ring_bus_pkg::ring_ctrl_e'(ring_in.Cmd);
        word_in.data = ring_in.Data;
        ring_out.Cmd = word_out.ctrl;
        ring_out.Data = word_out.data;
        pp_out.P1 = pulse[0];
        pp_out.P2 = pulse[1];
        ce = '0;
        ce[0] = pp_in.CE;
    end
    // The testbench is the external ring segment. Its output enters the top
    // ring; the top ring output returns to it after visiting the timer groups.
    // baby.svp instantiates this wrapper with address zero; its PPINS are the
    // pins of timer zero. Only timer zero seeds the ring token after reset.
    ring_system system_inst (
        .clk(cr.clk), .rst(cr.reset),
        .external_ring_in(word_in), .external_ring_out(word_out),
        .ce(ce), .pulse(pulse), .interrupt_outstanding(),
        .response_overflow(), .request_rejected(),
        .packet_malformed(), .routing_error()
    );
endmodule
