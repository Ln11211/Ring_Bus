import ring_bus_pkg::*;
module ring_node_stub(
    output ring_word_t ring_out,
    input ring_word_t ring_in,
    input logic rst,
    input logic clk
);

always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
    ring_out.ctrl <= CTRL_IDLE;
    ring_out.data <= 8'h00;
    end

    else begin
       ring_out <= ring_in; 
    end

end
endmodule