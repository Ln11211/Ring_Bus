// Top ring: visit the three groups of sixteen timers in address order.
module ddl1 (
    CLKRESET.clkresi cr,
    RBUS.rin lin, RBUS.rout lout,
    RBUS.rin d0in, RBUS.rout d0out,
    RBUS.rin d1in, RBUS.rout d1out,
    RBUS.rin d2in, RBUS.rout d2out
);
    assign d0out.Cmd = lin.Cmd;
    assign d0out.Data = lin.Data;
    assign d1out.Cmd = d0in.Cmd;
    assign d1out.Data = d0in.Data;
    assign d2out.Cmd = d1in.Cmd;
    assign d2out.Data = d1in.Data;
    assign lout.Cmd = d2in.Cmd;
    assign lout.Data = d2in.Data;
endmodule
