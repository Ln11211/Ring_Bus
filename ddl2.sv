// Registered router for a group of sixteen timers.
`include "rtl/ring_router.sv"
module ddl2 (
    CLKRESET.clkresi cr,
    RBUS.rin lin, RBUS.rout lout,
    RBUS.rin d0in, RBUS.rout d0out,
    RBUS.rin d1in, RBUS.rout d1out,
    RBUS.rin d2in, RBUS.rout d2out,
    RBUS.rin d3in, RBUS.rout d3out,
    input logic [6:0] base_addr
);
    ring_bus_pkg::ring_word_t upper_in, upper_out, lower_in, lower_out;
    assign upper_in.ctrl = ring_bus_pkg::ring_ctrl_e'(lin.Cmd);
    assign upper_in.data = lin.Data;
    assign lout.Cmd = upper_out.ctrl;
    assign lout.Data = upper_out.data;
    assign lower_in.ctrl = ring_bus_pkg::ring_ctrl_e'(d3in.Cmd);
    assign lower_in.data = d3in.Data;
    assign d0out.Cmd = lower_out.ctrl;
    assign d0out.Data = lower_out.data;

    assign d1out.Cmd = d0in.Cmd;
    assign d1out.Data = d0in.Data;
    assign d2out.Cmd = d1in.Cmd;
    assign d2out.Data = d1in.Data;
    assign d3out.Cmd = d2in.Cmd;
    assign d3out.Data = d2in.Data;

    ring_router #(.REGION_MASK(7'h70), .USE_RUNTIME_REGION_ADDR(1'b1)) router (
        .clk(cr.clk), .rst(cr.reset), .runtime_region_addr(base_addr),
        .lower_ring_in(lower_in), .lower_ring_out(lower_out),
        .upper_ring_in(upper_in), .upper_ring_out(upper_out),
        .routing_error()
    );
endmodule
