// mid level, wraps 4 groups of 4 wrapper
// The next line includes your lowest level dut
  `include <ddl1.sv>
module sl1(CLKRESET.clkresi cr,
           RBUS.rin lin, RBUS.rout lout,
           RBUS.rin d0in,RBUS.rout d0out,
           RBUS.rin d1in,RBUS.rout d1out,
           RBUS.rin d2in,RBUS.rout d2out
           );

            ddl1 l10(cr,lin,lout,
                     d0in,d0out,
                     d1in,d1out,
                     d2in,d2out);

endmodule : sl1
