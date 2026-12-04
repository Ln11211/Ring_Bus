// Eight 64-bit architectural registers. This block is their sole storage owner.
// Timer datapaths will provide hardware next values; tie hw_write_enable to zero
// until those blocks are connected. Control-bit positions are not guessed here.
module timer_regfile #(
    // Integrated interrupt logic includes bus writes and event priority in its
    // hardware next value. Standalone regfile keeps ordinary R/W behavior.
    parameter bit EXTERNAL_IRQ_STATE = 1'b0,
    parameter bit MASK_UNUSED_BITS = 1'b0
)(
    input logic clk,
    input logic rst,
    input logic reg_valid,
    input logic reg_write,
    input logic [4:0] reg_addr,
    input logic [63:0] reg_wdata,
    input logic [7:0] reg_wstrb,
    output logic [63:0] reg_rdata,
    output logic [4:0] reg_status,
    input logic [7:0] hw_write_enable,
    input logic [63:0] hw_next_value [0:7],
    output logic [63:0] registers [0:7]
);
    logic [63:0] registers_next [0:7];

    // Read snapshot is the current stored value, before the accepting edge.
    // Status is combinational so the adapter can capture it at that same edge.
    always_comb begin
        reg_rdata = '0;
        reg_status = 5'h00;
        if (reg_addr < 5'd8)
            reg_rdata = registers[reg_addr[2:0]];
        else
            reg_status = 5'h04;
    end

    always_comb begin
        for (int r = 0; r < 8; r++) begin
            registers_next[r] = registers[r];
            if (hw_write_enable[r]) registers_next[r] = hw_next_value[r];
            // Explicit initial collision policy: bus-written byte lanes win;
            // other lanes retain this cycle's hardware updates. Revisit event
            // priorities when implementing the interrupt/timer datapaths.
            if (reg_valid && reg_write && reg_addr == 5'(r)) begin
                for (int b = 0; b < 8; b++)
                    if (reg_wstrb[b])
                        registers_next[r][8*b +: 8] = reg_wdata[8*b +: 8];
            end
        end
        if (EXTERNAL_IRQ_STATE && hw_write_enable[7])
            registers_next[7] = hw_next_value[7];
        if (MASK_UNUSED_BITS) begin
            registers_next[0][61:48] = '0;
            registers_next[1][63:48] = '0;
            registers_next[2][62:49] = '0;
            registers_next[3][63:49] = '0;
            registers_next[4][62:49] = '0;
            registers_next[5][63:49] = '0;
            registers_next[6][63:51] = '0;
        end
        // The specification defines only four implemented bits in register 7.
        registers_next[7][63:4] = '0;
    end

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            for (int r = 0; r < 8; r++) registers[r] <= '0;
        end else begin
            for (int r = 0; r < 8; r++) registers[r] <= registers_next[r];
        end
    end
endmodule
