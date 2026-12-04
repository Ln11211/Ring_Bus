// One addressed timer endpoint for the professor's ring testbenches.
// Keep module name and positional port order identical to their dd instances.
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
module dd (
    CLKRESET.clkresi cr,
    RBUS.rin ring_in,
    RBUS.rout ring_out,
    input logic [6:0] address,
    PPINS.ppdevo pp_out,
    PPINS.ppdevi pp_in
);
    ring_bus_pkg::ring_word_t word_in, word_out;
    logic [1:0] pulse;
    // Flip this to 0 to restore the PDF-only counter behavior.
    localparam bit EXPERIMENTAL_PHASE_COUNT = 1'b1;
    always_comb begin
        word_in.ctrl = ring_bus_pkg::ring_ctrl_e'(ring_in.Cmd);
        word_in.data = ring_in.Data;
        ring_out.Cmd = word_out.ctrl;
        ring_out.Data = word_out.data;
        pp_out.P1 = pulse[0];
        pp_out.P2 = pulse[1];
    end
    timer_device #(.USE_RUNTIME_ADDR(1'b1),
                   .COUNT_PHASE_WHEN_DISABLED(EXPERIMENTAL_PHASE_COUNT),
                   .SUPPRESS_COMPAT_SIGN_IRQ(EXPERIMENTAL_PHASE_COUNT)) device_inst (
        .clk(cr.clk), .rst(cr.reset), .runtime_addr(address),
        .ring_in(word_in), .ring_out(word_out),
        .ce(pp_in.CE), .pulse(pulse), .interrupt_pending(),
        .interrupt_outstanding(), .response_overflow(),
        .request_rejected(), .packet_malformed()
    );
endmodule
