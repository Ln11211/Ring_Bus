# Questions for the professor (V1.2, 2026-11-24)

1. What are the exact zero-based bit positions of the accumulator enable and stop-on-overflow controls in register 0? The PDF calls one bit “64” in a 64-bit register. RTL currently uses bits 63 and 62.
2. Precisely how do the 49th threshold bits disable pulse transitions? V1.2 says the pulse goes high when `high_threshold >= accumulator` AND `low_threshold < accumulator`; should that condition define the output every cycle, or only trigger a state transition? Which register bits hold pulse 0 and pulse 1 state? RTL currently uses bit 63 in registers 2 and 4.
3. Confirm the intended arbitration when a returning idle token and a packet Start claim the same router output. RTL now preserves the Start and merges the token into that Start; this resolves the provided `baby.svp` test (0 UVM errors/fatals).
4. Does a partial write always start at the least-significant byte of the addressed register, or can it specify an offset or span multiple registers? RTL supports up to eight bytes starting at byte zero; a zero-byte write is a no-op.
5. What is the intended response to unsupported commands, malformed packets, and requests with invalid lengths? V1.2 specifies status 1 for invalid register in one table, but 0x04 in the timer section. RTL uses 0x04 and rejects other invalid requests without a response.
6. For register 7, when a bus clear, hardware event, and interrupt acknowledgement happen together, what wins? Should a repeated cause arriving while an interrupt request is outstanding survive its acknowledgement? RTL retains repeated events and gives new hardware events highest priority.
7. How many requests may target one timer concurrently? A ring link has no backpressure; the current timer has a 16-response FIFO and exposes a sticky overflow flag if exceeded.
8. Are CE inputs guaranteed synchronous to the common 200 MHz clock? RTL samples CE directly for level and edge modes.
9. What maximum router latency and collision behavior are required? RTL uses one registered cycle per router port and flags two simultaneous inputs claiming one output. Idle token visits every sub-ring.
10. Does `baby.svp` test a single timer only, or is there a separate professor-provided hierarchy test/wrapper? The `dd` instance in the visible `top` is a single address-zero device.
