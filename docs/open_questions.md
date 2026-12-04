# Questions for the professor — ring bus project V1.2

Use these questions with `272proj02F26_pdf.pdf`. Each entry explains the hardware involved and the choice our current RTL makes. Questions 1–5 and 11 are the most likely to require a code change.

## 1. Which bits enable and stop the prescaler?

**Question:** What are the exact *zero-based* bit positions of the accumulator enable and stop-on-overflow controls in register 0?

**Context and background:** Each timer has eight registers, numbered 0–7. Register 0 is 64 bits wide: its low 48 bits hold the accumulator, and its upper bits control how the accumulator runs. An enabled accumulator adds the phase increment each clock. The stop control determines whether it disables itself after overflow. A 64-bit register's bit numbers are 0 through 63.

**Conflict right now:** The PDF calls the enable control “bit 64” and the stop control “bit 63.” Bit 64 does not exist in a 64-bit register. We assumed the PDF counted from one and implemented enable at bit 63 and stop at bit 62. Both positions are parameters in `timer_device.sv` so they can be changed.

## 2. What is the exact pulse-output rule?

**Question:** Does the V1.2 range condition define a pulse's output on *every clock*, or does it only trigger a change to a state that remains high or low afterward? What does bit 48 of each 49-bit threshold do to disable a comparison? Which bit stores each pulse's current output state?

**Context and background:** A timer has two pulse outputs. For each one, a pair of registers supplies a high and low threshold, compared with the 48-bit accumulator. V1.2 says the output goes high when `high_threshold >= accumulator` **and** `low_threshold < accumulator`. The PDF also says the thresholds are 49 bits to permit disabling a comparison, and refers to a stored pulse-output state in register 2. These details determine when the output rises, falls, and generates an interrupt.

**Conflict right now:** “Goes high” could describe either a continuous range test or an event that changes a retained state. The PDF does not define which bit-48 value disables which comparison, or clearly locate the second pulse's state bit. Our RTL evaluates the range every clock and uses bit 63 in registers 2 and 4 for the two states. We need the exact rule before treating pulse behavior as final.

## 3. Which invalid-register error code should a response send?

**Question:** Should ReadResponse and WriteResponse carry status `5'h01` or `5'h04` when a timer register address does not exist?

**Context and background:** The command/register byte has a 3-bit command and a 5-bit register-or-status field. For a request, that lower field identifies a register. For a response, it reports success or an error. Only timer registers 0–7 exist, so an access to register 8 or higher should report an error.

**Conflict right now:** The V1.2 command table says `1` means invalid register, but the timer section explicitly specifies error code `0x04`. Our RTL and self-checking tests use `0x04`. This is a direct contradiction in the same PDF.

## 4. How are partial and block writes addressed?

**Question:** When a WriteRequest has fewer than eight data bytes, do they always start at the least-significant byte of the specified register? May one request span consecutive registers, start at a nonzero byte offset, or carry zero data bytes?

**Context and background:** Each timer register holds eight bytes. The ring packet contains a starting register address and a stream of data bytes, but no explicit byte offset or payload-length field; End marks the final byte. A partial write must leave untouched register bytes unchanged. The PDF also mentions possible block writes across internal registers without defining the timer's exact mapping.

**Conflict right now:** Our receiver accepts at most eight payload bytes. The first byte writes bits `[7:0]` of the selected register, the second writes `[15:8]`, and so on. A zero-byte write succeeds without changing the register. A write cannot span registers. Another mapping would require changes to packet buffering, addressing, and write commit logic.

## 5. What should happen when a token and a packet need the same router output?

**Question:** If a returning idle token and a packet Start arrive together and both need the same router output, should the router merge the token into the Start byte? What if that Start already has its token bit set?

**Context and background:** An idle token is permission to send a packet. The router has two input links and two output links, each carrying only one 10-bit word per clock. If two incoming words need one output on the same clock, simply choosing one would lose the other. We encountered this collision while testing the full 48-timer ring.

**Conflict right now:** We changed the router to forward the packet Start and set its token bit, merging the idle token with that packet. The directed router and full-system tests pass. The PDF does not explicitly say this is the required merge rule, particularly when the packet already carries a token. Please confirm it.

## 6. What is the priority when interrupt actions coincide?

**Question:** If software clears an interrupt bit in register 7 on the same clock that hardware sets it, which action wins? If an InterruptResponse acknowledges a cause while that cause happens again, should the new occurrence remain pending? Does acknowledgement clear only the causes named in its auxiliary field?

**Context and background:** Register 7 holds four sticky interrupt causes: two pulse rises, counter sign change, and accumulator overflow. Software can write those bits; hardware can set them; an interrupt acknowledgement can clear them. Two or three of those actions can occur at the same clock edge, and hardware needs one unambiguous next value.

**Conflict right now:** Our RTL gives a new hardware event priority over a simultaneous clear and retains causes that repeat while an interrupt request is outstanding. It clears the acknowledged cause mask. The PDF does not define the ordering for simultaneous actions.

## 7. What response is required for malformed or unsupported packets?

**Question:** Should a timer ignore, respond to, or otherwise flag a reserved command, malformed framing, or an invalid payload length? If it must respond, which command and status code should it use?

**Context and background:** Commands 0–5 are defined; commands 6–7 are reserved. A packet may also end too early or contain more bytes than our current receiver can store. A response policy matters to software waiting for an answer and to token circulation.

**Conflict right now:** Our receiver detects malformed framing, but the command adapter does not send a bus response for malformed or unsupported requests. It exposes a diagnostic instead. The PDF does not specify an error response for those cases.

## 8. How many requests may be outstanding to one timer?

**Question:** Is there a maximum number of simultaneous requests aimed at one timer? What should the timer do if it has accepted requests but has no space left to hold their responses?

**Context and background:** The incoming ring has no ready/backpressure wire. A timer can receive requests faster than it can transmit responses because sending a response requires the token. Therefore it needs finite response storage, or a rule that limits request traffic.

**Conflict right now:** Each timer has a 16-entry response FIFO. When full, it raises a sticky overflow diagnostic and does not commit a write whose response cannot be stored. The PDF does not specify the allowed request count, required FIFO depth, or overflow behavior.

## 9. Is CE synchronous to the shared clock?

**Question:** Is every timer's external CE input guaranteed to change synchronously with the shared 200 MHz clock? If not, what synchronization and edge-detection latency is expected?

**Context and background:** Counter modes 1–2 test CE's level on a prescaler overflow; modes 3–4 count CE edges. If CE changes near a clock edge, a flip-flop can sample it unpredictably unless it is synchronized first. Synchronization changes the cycle on which an edge is observed.

**Conflict right now:** Our RTL samples CE directly once per clock and remembers its previous value for edge detection. That is appropriate if CE is already synchronous, but the PDF does not clearly state the CE timing contract.

## 10. What latency and packet-collision rules apply to routers?

**Question:** Is there a required number of clocks for a packet to cross each router or the entire hierarchy? Can two *non-idle packets* arrive simultaneously needing the same output, and if so, how should the router retain both without an explicit backpressure signal?

**Context and background:** Our routers register their outputs, adding one clock per hop. An ordinary packet is routed by the destination in Start; the decision is held until End. Unlike an idle token, a packet contains several bytes that must remain ordered. If two packet streams need the same output, one cannot be sent immediately.

**Conflict right now:** We handle the idle-token/Start collision in question 5. A collision between two packet streams still raises `routing_error`; there is no full-packet buffering or upstream stall mechanism. The PDF discusses average latency but does not clearly define a required collision policy.

## 11. Should the external counter run when register 0 disables accumulation?

**Question:** When register 0's accumulation enable is clear, should modes 1 and 2 of the external counter still count phase-increment wraps? If that count crosses the sign boundary, should the timer send a sign-change interrupt?

**Context and background:** The professor confirmed that CE is an external pin and is separate from register 0's bit 64. Register 0 contains the accumulator and its enable control; register 1 holds the phase increment. Counter modes 1 and 2 count a prescaler overflow when external CE has the selected level. The PDF says the enable bit determines whether the accumulator advances. In `child.svp` and `teen.svp`, register 0's enable remains clear while the phase increment is `2^40`; after CE stays high for 2048 clocks, the UVM model expects eight counter increments. The professor said exceptions were disabled in those earlier benches and enabled in `adult.svp`.

**Conflict right now:** With accumulation disabled, the PDF reading gives no accumulator overflow and no mode-1 counter increments. The earlier UVM model expects those increments. An experimental switch in `dd.sv` now counts a separate phase wrap for counter modes 1 and 2 while accumulation is disabled, and suppresses only sign-change interrupts caused by those compatibility counts. With the switch enabled, `baby.svp`, `child.svp`, `teen.svp`, and `adult.svp` all report zero UVM errors; adult still completes after 109,239 driver clocks. With the switch disabled, adult and baby pass but child and teen fail counter readback checks. The CE clarification establishes that CE and register 0's enable are distinct; it does not say whether a separate prescaler should continue running while accumulation is disabled. Please confirm that behavior and whether such counter increments should raise the sign-change interrupt.
