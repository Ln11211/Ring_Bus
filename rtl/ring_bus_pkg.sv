package ring_bus_pkg;
typedef enum logic [1:0] {
    CTRL_IDLE  = 2'b00,
    CTRL_START  = 2'b01,
    CTRL_CONTINUE = 2'b10,
    CTRL_END = 2'b11
} ring_ctrl_e;

typedef enum logic [2:0] {
    CMD_READ_REQ  = 3'b000,
    CMD_READ_RESP  = 3'b001,
    CMD_WRITE_REQ = 3'b010,
    CMD_WRITE_RESP = 3'b011,
    CMD_INTR_REQ = 3'b100,
    CMD_INTR_RESP = 3'b101
} ring_cmd_e;

typedef struct packed {
    ring_ctrl_e ctrl;
    logic [7:0] data;
} ring_word_t;

localparam int ADDR_W = 7;
localparam int DATA_W = 8;
localparam int REG_W = 64;

endpackage