// bottom level (groups of 4 devices) wrapper
// The next line includes your lowest level dut
  `include <ddl3.sv>
module sl3(CLKRESET.clkresi cr,
           RBUS.rin lin, RBUS.rout lout,
           RBUS.rin d0in,RBUS.rout d0out,
           RBUS.rin d1in,RBUS.rout d1out,
           RBUS.rin d2in,RBUS.rout d2out,
           RBUS.rin d3in,RBUS.rout d3out,
           input reg [6:0] base_addr
           );

            ddl3 l03(cr,lin,lout,
                     d0in,d0out,
                     d1in,d1out,
                     d2in,d2out,
                     d3in,d3out,
                     base_addr);

endmodule : sl3
