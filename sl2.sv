// mid level, wraps 4 groups of 4 wrapper
// The next line includes your lowest level dut
  `include <ddl2.sv>
module sl2(CLKRESET.clkresi cr,
           RBUS.rin lin, RBUS.rout lout,
           RBUS.rin d0in,RBUS.rout d0out,
           RBUS.rin d1in,RBUS.rout d1out,
           RBUS.rin d2in,RBUS.rout d2out,
           RBUS.rin d3in,RBUS.rout d3out,
           input reg [6:0] base_addr
           );

            ddl2 l02(cr,lin,lout,
                     d0in,d0out,
                     d1in,d1out,
                     d2in,d2out,
                     d3in,d3out,
                     base_addr);

endmodule : sl2
