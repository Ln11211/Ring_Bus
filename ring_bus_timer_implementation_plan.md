# Ring Bus and Timer/Counter Project

## Synthesizable SystemVerilog Implementation Plan

Use this guide together with the original specification. The specification is authoritative if the two disagree.

### Implementation status — November 23, 2026

All RTL modules in section 18 are implemented, including the complete 48-timer hierarchy. The register file owns architectural state; timer helpers compute next values. `timer_event_counter` owns only CE history, and `timer_interrupts` owns outstanding/repeated-event bookkeeping.

Current explicit assumptions (not professor-confirmed corrections):

- Register 0 enable defaults to bit 63 and stop-on-overflow to bit 62 (`ENABLE_BIT`, `STOP_BIT`). The specification's bit 64 is interpreted as one-based numbering for these controls.
- Pulse output state is bit 63 in registers 2 and 4 (`PULSE_STATE_BIT`). Thresholds are bits 48:0; bit 48 may disable a comparison, but its encoding remains undefined. The V1.2 comparison is a range: high threshold >= pre-edge accumulator and low threshold < accumulator. The 49th-bit disable meaning remains to clarify.
- CE inputs are synchronous to the shared clock. Modes 1–2 increment only on prescaler overflow and their CE level; modes 3–4 use CE edges. Modes 5–7 hold the counter.
- Bus-written byte lanes override same-cycle arithmetic updates; untouched lanes keep hardware updates. Arithmetic events are computed from pre-write state. For interrupt register 7, software writes override acknowledgement clears, then hardware events set bits last. Repeated events during an outstanding interrupt survive its acknowledgement.
- Payloads cover one register only, at most eight little-endian bytes starting at byte zero. Zero-byte writes are no-ops. Block transfers are not implemented.
- Invalid-register reads return status 0x04 without a data payload. Unsupported command/length combinations are rejected with a diagnostic, without inventing an unspecified wire error code.
- Each timer has a 16-entry response FIFO. Requesters must bound outstanding traffic; overflow is sticky and prevents a write whose response cannot be stored.
- Timers occupy 0x00–0x2F. Addresses 0x30–0x3F belong to the external requester/controller group and keep bit 6 zero. Addresses 0x40–0x7F have no endpoint in this implementation; there is no timeout response for unmapped destinations.
- The top ring connects three group routers and the external group. Each group contains four base routers plus a group router; each base contains four timers plus a base router. Router paths are registered with one-cycle latency and no packet duplication.
- Idle tokens descend from a router's upper input into its lower subtree, then ascend when received back at its lower input. Only timer 0 seeds the token after reset. External endpoints must disable token seeding.

Professor `baby.svp` uses `dd.sv` as an interface wrapper around the whole ring. The wrapper maps the testbench input/output to `ring_system` and timer-zero CE/pulse pins. The first UVM token watchdog is resolved, but the first transaction currently stalls because the response Start word is missing at the testbench output. This remains an integration failure to debug.

Top-level connection: `external_ring_out -> external requester/controller endpoints -> external_ring_in`. `ce[47:0]` maps directly to timer addresses; `pulse[2*address +: 2]` contains that timer's two pulse outputs. Diagnostic buses expose response overflow, rejected requests, malformed local packets, and router conflicts.

Build source order is in `rtl/files.f`. Use `./scripts/synthesize.py ring_system` for synthesis through the supplied `sv_synth` flow. The wrapper now analyzes/elaborates parameterized designs and rejects unresolved references, rather than accepting black boxes or flagging informational loop optimization as an error. Synthesis timing uses the course script's library and constraints, not physical-design signoff.


Build from the smallest useful system outward:

~~~text
protocol -> packet engines -> ring node -> timer device -> base ring/router -> full hierarchy
~~~

Do not begin with the complete 48-timer hierarchy. First prove that one device can correctly receive, forward, consume, and generate packets.

---

## 1. Goals and constraints

The final design should:

- Be synthesizable SystemVerilog.
- Use one shared clock, nominally 200 MHz.
- Use a 10-bit ring interface per link: 2 control bits and 8 data bits.
- Support Idle, Start, Continue, and End control codes.
- Support packets, token passing, reads, writes, and interrupts.
- Implement timer/counter registers and behavior.
- Implement hierarchical routing through sub-rings.
- Preserve packet ordering and token circulation.

This document covers synthesizable RTL blocks and their implementation order. Testbench architecture and implementation details are maintained separately.

Use active-high asynchronous reset (`rst`) and nonblocking assignments for sequential logic. Use `sv_vcs` for simulation and `sv_synth` for synthesis. The user implements the RTL; the assistant reviews it and writes RTL when requested.

---

## 2. Resolve ambiguities first

Keep an open_questions.md file and record the professor's answers.

1. V1.2 assigns timers 7'h00–7'h2F, testbench sources 7'h30–7'h3E, and interrupt controller 7'h3F; all have address bit 6 clear. Confirm how legacy V1.0 addresses should be handled if still tested.
2. The timer description refers to register bit 64, although a 64-bit register normally has bits 63:0. Confirm the intended control-bit positions.
3. Confirm the exact number and arrangement of router nodes at the base, group, and top hierarchy levels.
4. Confirm the response destination for read/write requests. Normally, it is the original request source.
5. Confirm behavior when a packet has a token but is not addressed to the local device.
6. Confirm whether a response can start immediately after End or must wait.
7. Confirm how partial writes identify their valid byte range and whether timer block transfers are required.
8. Clarify the statement about the token field on Continue/End words. Do not clear data bit 7: payload bytes and command codes 4–5 require it. Interpret token ownership only on Idle/Start.
9. Define priority when a bus write coincides with an increment, overflow, pulse transition, or interrupt event.
10. Resolve pulse numbering, the second pulse state-bit location, and simultaneous high/low comparisons.
11. Confirm router latency requirements before choosing buffered or streaming transfer.

Do not silently invent behavior for these points. Isolate assumptions in parameters or helper functions.

---

## 3. Define common protocol types

Create rtl/ring_bus_pkg.sv.

~~~systemverilog
typedef enum logic [1:0] {
    CTRL_IDLE     = 2'b00,
    CTRL_START    = 2'b01,
    CTRL_CONTINUE = 2'b10,
    CTRL_END      = 2'b11
} ring_ctrl_e;

typedef struct packed {
    ring_ctrl_e ctrl;
    logic [7:0] data;
} ring_word_t;

localparam int ADDR_W = 7;
localparam int DATA_W = 8;

localparam logic [2:0] CMD_READ_REQ  = 3'd0;
localparam logic [2:0] CMD_READ_RESP = 3'd1;
localparam logic [2:0] CMD_WRITE_REQ = 3'd2;
localparam logic [2:0] CMD_WRITE_RESP = 3'd3;
localparam logic [2:0] CMD_INTR_REQ  = 3'd4;
localparam logic [2:0] CMD_INTR_RESP = 3'd5;

function automatic logic [7:0] make_tok_dest(
    input logic token,
    input logic [6:0] destination
);
    return {token, destination};
endfunction

function automatic logic [7:0] make_cmd_reg(
    input logic [2:0] command,
    input logic [4:0] reg_or_aux
);
    return {command, reg_or_aux};
endfunction
~~~

The first packet byte is {token, destination[6:0]}. The source byte is {1'b0, source[6:0]}.

---

## 4. Synthesizable coding rules

- Use always_ff for registers and state.
- Use always_comb for next-state and combinational decisions.
- Give every combinational output a default.
- Avoid delays, initial blocks, file I/O, classes, queues, and dynamic arrays in the DUT.
- Use bounded packet buffers.
- Reset every protocol state and register explicitly.
- Avoid multiple procedural drivers.
- Prefer enumerated states over magic numbers.
- Use consistent current/next names such as state_q/state_d.

---

## 5. Milestone 1: one-device ring loop

### Objective

Prove that the 10-bit link and idle traffic work before implementing packets.

Create a minimal ring_node_stub with:

~~~systemverilog
input  logic       clk;
input  logic       rst;
input  ring_bus_pkg::ring_word_t ring_in;
output ring_bus_pkg::ring_word_t ring_out;
~~~

Initially, forward the received word to the output with the intended one-cycle latency.

### Checks

- Reset produces known outputs.
- Idle words circulate continuously.
- Output matches the expected delayed input.
- No X values appear after reset.

### Deliverable

A registered forwarding node with active-high asynchronous reset to Idle and zero data.

Status: implemented and simulation-tested for reset and all 1,024 link words. The stub is a learning milestone; `ring_node` replaces its role in the final system.

---

## 6. Milestone 2: packet receiver

Create a reusable receiver that accepts one 10-bit word per clock.

Responsibilities:

- Detect Start.
- Capture Tok/Dest.
- Capture Source.
- Capture Cmd/Reg.
- Collect optional data bytes.
- Detect End.
- Report packet completion.
- Detect malformed sequences.

Suggested outputs:

~~~systemverilog
packet_active
packet_complete
packet_malformed
packet_token
packet_destination[6:0]
packet_source[6:0]
packet_command[2:0]
packet_reg_or_aux[4:0]
packet_data
packet_data_count
~~~

Suggested states:

~~~text
RX_IDLE
RX_SOURCE
RX_COMMAND
RX_DATA
~~~

For a three-byte packet:

~~~text
Start     -> capture Tok/Dest
Continue  -> capture Source
End       -> capture Command/Register and complete
~~~

For a longer packet, remain in RX_DATA until End. End carries the final byte; store that byte before reporting completion.

The initial receiver supports eight payload bytes (`packet_data[63:0]`) and a four-bit byte count. This is a single-register implementation limit, not a general bus limit. Extend it if block transfers are required. Completion and malformed indications are one-cycle pulses. Preserve completed fields until the next Start. Reject oversized payloads without indexing outside the buffer. The receiver observes traffic; it does not own forwarding or token arbitration.

Test three-byte requests, longer responses, idle gaps, missing Start, early End, and unexpected control codes.

---

## 7. Milestone 3: forwarding

Create a device that initially forwards every word.

Then make forwarding packet-aware:

- A packet begins at Start.
- Every byte is forwarded until End.
- A local packet cannot start while a received packet is active.

Instantiate four nodes in a ring. Inject a packet and confirm that every node sees all bytes in order.

---

## 8. Milestone 4: destination matching

Add a local address parameter:

~~~systemverilog
parameter logic [6:0] DEVICE_ADDR = 7'h00;
~~~

At Start, decode:

~~~systemverilog
packet_token       = ring_in_word.data[7];
packet_destination = ring_in_word.data[6:0];
~~~

A device is the target when packet_destination equals DEVICE_ADDR.

The destination determines who consumes a packet. The source identifies who generated it and must not be used as the consume decision.

---

## 9. Milestone 5: token handling

Treat packet forwarding and token handling as separate decisions.

When a device captures a token in a Start byte:

~~~text
input  Tok/Dest = {1'b1, destination}
output Tok/Dest = {1'b0, destination}
~~~

The rest of the packet must still be forwarded or consumed correctly.

Useful flags:

~~~systemverilog
logic token_seen_q;
logic token_captured_q;
logic packet_owned_q;
logic response_pending_q;
~~~

### Main cases

Idle token: a device may capture it and begin a local packet on a later cycle.

Token-bearing packet addressed to this device: the destination normally captures the token, consumes the packet, and later uses the token to send a response.

Token-bearing packet addressed elsewhere: the device normally forwards the packet. It must not consume the packet merely because the token bit is set.

The source starts a transaction, but it does not automatically retain the token. The token is a circulating permission, not an address field.

### Tests

- Idle token passes through all nodes.
- A device captures an idle token and sends a packet.
- A destination captures a token-bearing request.
- A response returns with token permission.
- No two devices transmit simultaneously.
- A token is never duplicated or lost.

---

## 10. Milestone 6: packet transmitter

Create a bounded packet transmitter. Do not use a dynamic queue in synthesizable RTL.

Suggested states:

~~~text
TX_IDLE
TX_SEND_TOK_DEST
TX_SEND_SOURCE
TX_SEND_COMMAND
TX_SEND_DATA
TX_DONE
~~~

The transmitter generates Start on the first byte, Continue on intermediate bytes, and End on the last byte.

It must not start until the device owns the token and the received packet has ended.

Suggested interface:

~~~systemverilog
input  logic       tx_start;
input  logic [7:0] tx_tok_dest;
input  logic [7:0] tx_source;
input  logic [7:0] tx_cmd_reg;
input  logic [7:0] tx_data [MAX_DATA_BYTES];
input  logic [7:0] tx_data_count;
output logic       tx_busy;
output logic       tx_done;
output ring_word_t tx_word;
~~~

---

## 11. Milestone 7: timer register file

Create timer_regfile.sv with registers 0 through 7.

Requirements:

- Every register is 64 bits.
- Invalid accesses return error code 8'h04.
- Reads can occur at any time.
- Writes update atomically.
- Partial writes preserve bytes that were not included.

Use a shadow buffer and byte-valid mask:

~~~systemverilog
logic [63:0] write_buffer_q;
logic [7:0]  write_byte_valid_q;
~~~

For every incoming byte:

~~~systemverilog
write_buffer_d[8*byte_index +: 8] = received_byte;
write_byte_valid_d[byte_index] = 1'b1;
~~~

At packet completion, valid byte lanes receive new values. Unwritten lanes preserve ongoing hardware behavior; do not restore a snapshot from packet start that would undo intervening increments. Define write-versus-hardware-update priority explicitly.

Do not expose a partially received value to timer logic before the packet completes.

---

## 12. Milestone 8: read and write commands

Implement command dispatch and response construction in `timer_bus_adapter.sv`. It remembers the requester, drives register operations, returns status/data, and passes interrupt acknowledgements to interrupt logic.

### Read request flow

1. Receive a complete packet.
2. Confirm the destination matches the local address.
3. Confirm ReadRequest.
4. Read the selected register.
5. Construct a ReadResponse.
6. Set response source to the local device.
7. Set response destination to the original request source.
8. Return the response using the captured token when required.

### Write request flow

1. Receive a complete packet.
2. Confirm the destination matches the local address.
3. Confirm WriteRequest.
4. Collect data bytes.
5. Atomically update the selected register.
6. Construct a WriteResponse.
7. Return status zero or the appropriate error code.

For a request:

~~~text
request source      = requester
request destination = target device
~~~

For the response:

~~~text
response source      = target device
response destination = original requester
~~~

Store the request source while receiving the request.

---

## 13. Milestone 9: timer core

Build the timer logic independently from the ring interface.

### Prescaler

Implement the 48-bit accumulator and phase increment:

~~~systemverilog
logic [47:0] accumulator_q;
logic [47:0] phase_increment_q;
logic        accumulator_overflow;
~~~

When enabled:

~~~text
sum = accumulator + phase_increment
accumulator = sum[47:0]
overflow = carry out
~~~

The overflow event sets the corresponding interrupt condition.

### Pulse outputs

For each pulse generator:

- Compare the accumulator with the high threshold.
- Set the output high when the high condition occurs.
- Compare with the low threshold.
- Set the output low when the low condition occurs.

Confirm exact register bit positions before finalizing this logic.

### External counter

Implement:

~~~text
0: no increment
1: increment while CE is high
2: increment while CE is low
3: increment on CE rising edge
4: increment on CE falling edge
5-7: reserved; no change
~~~

Store the previous CE value for edge detection:

~~~systemverilog
ce_rise = (ce_q == 1'b0) && (ce == 1'b1);
ce_fall = (ce_q == 1'b1) && (ce == 1'b0);
~~~

Detect counter sign changes by comparing old and new sign bits.

---

## 14. Milestone 10: interrupts

Interrupt conditions are sticky until cleared by a register write or interrupt acknowledgement.

~~~text
bit 0: pulse 0 low-to-high
bit 1: pulse 1 low-to-high
bit 2: counter sign change
bit 3: accumulator overflow
~~~

Suggested state:

~~~systemverilog
logic [3:0] interrupt_pending_q;
logic       interrupt_outstanding_q;
~~~

Recommended sequence:

~~~text
hardware event -> set interrupt bit
interrupt bit set -> create InterruptRequest
interrupt response -> acknowledge the outstanding request
~~~

The timer must not send another interrupt request until the previous request receives an InterruptResponse. Retain new pending causes while waiting, and define acknowledgement-versus-new-event priority.

The interrupt destination is normally 7'h3F.

---

## 15. Milestone 11: base ring

Instantiate four timer devices and one router in a local ring.

Verify:

- Local timer accesses are consumed.
- Packets for another timer are forwarded.
- Responses circulate correctly.
- Idle token circulation continues after every transaction.
- A timer can generate an interrupt without a preceding request.

Do not add higher-level routing until this ring is stable.

---

## 16. Milestone 12: router

Create a router with lower- and upper-ring interfaces:

~~~systemverilog
lower_ring_in
lower_ring_out
upper_ring_in
upper_ring_out
~~~

The router needs parameters describing its location:

~~~systemverilog
parameter logic [1:0] BASE_RING_ID = 2'd0;
parameter logic [1:0] GROUP_ID     = 2'd0;
~~~

Destination fields:

~~~text
destination[1:0] -> device within base ring
destination[3:2] -> base ring within group
destination[5:4] -> larger group
~~~

At each level:

- Keep the packet on the current ring if it belongs there.
- Move it upward if the destination is outside the current lower region.
- Move it downward when the upper destination selects this router's region.

Choose buffered or streaming routing after confirming the latency requirement. Complete-packet buffering adds latency beyond the specification’s simple per-node routing model; it is not a settled requirement. Develop the router and base ring together.

During transfer:

1. Stop the packet from continuing on the old ring.
2. Inject it into the new ring.
3. Send idle without token on the old ring as specified.
4. Preserve the token state.
5. Ensure the packet exists on only one ring.

---

## 17. Milestone 13: hierarchy

Build gradually:

1. One base ring containing four timers and one router.
2. Four base rings forming one 16-timer group.
3. Three timer groups, providing 48 timers.
4. Add the testbench group and interrupt-controller address.

Test same-device, same-base-ring, different-base-ring, different-group, interrupt-controller, and testbench-originated accesses.

---

## 18. RTL block inventory and ownership

All modules below are implemented. These boundaries separate packet transport, timer state updates, and routing.

### Shared definitions and ring communication

| File / module | Purpose |
|---|---|
| `ring_bus_pkg.sv` | Package containing shared types, widths, control codes, command codes, and protocol constants. Not a hardware module. |
| `ring_node_stub.sv` | Initial one-cycle forwarding exercise. Implemented and simulation-tested; replaced by the full node in the final system. |
| `ring_packet_rx.sv` | Decode headers and payload, detect completion and malformed framing. Implemented. |
| `ring_packet_tx.sv` | Serialize headers and payload with Start, Continue, End, and little-endian byte order. |
| `ring_node.sv` | Combine RX/TX with destination matching, forwarding, local packet consumption, token capture/release, and transmit arbitration. |

Token handling initially lives inside `ring_node`; a separate token module is not required. Device 0 starts the token once after reset; other devices reset to Idle without token.

### Timer device

| Module | Purpose |
|---|---|
| `timer_bus_adapter.sv` | Dispatch read/write commands, remember requester addresses, construct responses, and pass interrupt acknowledgements to interrupt logic. |
| `timer_regfile.sv` | Decode registers 0–7, select read data, coordinate atomic byte-masked writes, and return invalid-register status 0x04. |
| `timer_prescaler.sv` | Implement the 48-bit phase accumulator/increment, enable/stop behavior, and overflow event. |
| `timer_pulse_gen.sv` | Compare accumulator values with high/low thresholds, maintain one pulse state, and report rising-edge events. Instantiate twice. |
| `timer_event_counter.sv` | Implement the 48-bit external counter, CE level/edge modes, and sign-change event. |
| `timer_interrupts.sv` | Maintain sticky causes, software writes, acknowledgements, and outstanding interrupt-request state. |
| `timer_device.sv` | Integrate the ring node, bus adapter, register interface, timer datapath, and interrupt logic into one addressable device. |

Every architectural register has exactly one sequential owner: `timer_regfile`. The register interface and datapath must not independently drive the same state. Resolve hardware events and bus writes in one explicit next-state decision.

### Routing and hierarchy

| Module | Purpose |
|---|---|
| `ring_router.sv` | Connect lower/upper rings, route packet streams by destination region, suppress the old path during transfers, and circulate the idle token through every device. |
| `base_ring.sv` | Connect four timer devices and one router; expose the router's upper connection. |
| `ring_group.sv` | Connect four base rings into a 16-timer group with routing to the next level. |
| `ring_system.sv` | Connect three 16-timer groups (48 timers) and expose the external requester/controller connection. |

The implemented top-level wiring preserves addresses `7'h30–7'h3F` for the external group; see the explicit assumptions above.

---

## 19. Suggested repository structure

~~~text
rtl/
  ring_bus_pkg.sv
  ring_node_stub.sv
  ring_packet_rx.sv
  ring_packet_tx.sv
  ring_node.sv
  ring_router.sv
  timer_bus_adapter.sv
  timer_regfile.sv
  timer_prescaler.sv
  timer_pulse_gen.sv
  timer_event_counter.sv
  timer_interrupts.sv
  timer_device.sv
  base_ring.sv
  ring_group.sv
  ring_system.sv


docs/
  open_questions.md
  protocol_notes.md
  address_map.md
~~~

---

## 20. Definition of done

Do not move to the next major milestone until the current one has:

- Compiled cleanly.
- Passed directed tests.
- Passed reset tests.
- Produced understandable waveforms.
- Exercised normal and corner cases.
- Included assertions for important rules.
- Been committed with a short verification description.

Implementation progression (steps 1–10 are implemented; step 11 is ongoing validation):

1. Protocol package and forwarding stub — implemented; stub simulation passed.
2. Packet receiver — implemented.
3. Packet transmitter.
4. Full ring node and token handling.
5. Register interface and read/write response path.
6. Timer prescaler, pulse generators, and external counter.
7. Interrupt handling and complete timer device.
8. Router and four-timer base ring, developed together.
9. Sixteen-timer group.
10. Full 48-timer system.
11. System validation, synthesis, and timing assessment at 200 MHz.

Simulate each block as it becomes usable and synthesize at meaningful checkpoints.

---

## 21. Final integration checklist

- [ ] Every link is exactly 10 bits.
- [ ] Control codes are preserved.
- [ ] Packets use correct Start, Continue, and End markers.
- [ ] Token is handled only in the first byte.
- [ ] Destination is decoded from bits [6:0].
- [ ] Source has reserved bit 7 equal to zero.
- [ ] Commands and register/auxiliary fields are encoded correctly.
- [ ] Data is transmitted little-endian.
- [ ] Read and write responses return to the original source.
- [ ] Invalid registers return the specified error.
- [ ] Partial writes are atomic.
- [ ] Timer overflow and pulse events work.
- [ ] External counter modes work.
- [ ] Interrupt bits are sticky and acknowledgeable.
- [ ] Token circulation survives valid transactions.
- [ ] Routers move packets to the correct ring.
- [ ] Packets do not exist on two rings simultaneously.
- [ ] The full hierarchy passes directed and randomized tests.

Keep the packet engine, timer core, and router logically separate. Make each block correct in isolation, connect them through explicit interfaces, and only then verify the complete hierarchy.

