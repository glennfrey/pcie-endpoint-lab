# Verification Plan

## 1. Strategy

Verify the DUT at packet and stream levels. A software reference model predicts target-memory updates and successful CplD packets. Monitors reconstruct complete packets before calling the scoreboard. Stream-level checkers independently verify backpressure and framing.

## 2. Testbench architecture

```text
Sequence / directed test
          │
          ▼
   RX transaction ──► RX driver ──► DUT RX
                                      │
Reference model ◄── RX monitor        │
          │                           │
          ▼                           ▼
   expected CplD                 TX monitor
          │                           │
          └────────► Scoreboard ◄─────┘
                            │
                    pass/fail + debug log

RX/TX monitors ──► functional coverage
Interface SVA    ──► immediate protocol failures
```

For UVM, place RX and TX interfaces in separate agents. Use a passive completion agent if TX only needs monitoring. Keep the reference model outside the driver so expected results do not depend on DUT timing.

## 3. Directed test matrix

| ID | Feature | Stimulus | Required check |
|---|---|---|---|
| D01 | Reset | Reset during idle | No RX acceptance or TX launch until release |
| D02 | MWr | Length 1, full BE | Correct memory update; no completion |
| D03 | MRd/CplD | Read previously written DWORD | All header fields and payload match model |
| D04 | Multi-DW | Write/read lengths 2, 4, 16, 32 | Exact payload and EOP position |
| D05 | Requester/tag | Vary both fields | Completion returns original values |
| D06 | Lower address | Reads at different aligned offsets | Correct Lower Address and data |
| D07 | RX backpressure | Queue requests while DUT processes | No accepted beat is lost or duplicated |
| D08 | TX backpressure | Stall each TX beat position | Stable valid/data/SOP/EOP |
| D09 | CplH starvation | Zero header credits | No launch until UpdateFC |
| D10 | CplD starvation | Insufficient data credits | No launch until enough credits |
| D11 | Simultaneous FC | UpdateFC on first TX handshake | Credits reflect update minus consumption |
| D12 | BAR miss | Start outside BAR | Error 5; no completion/memory update |
| D13 | End crosses BAR | Start inside, end outside | Error 5; no partial operation |
| D14 | MSE disabled | Read/write with Memory Space disabled | Error 6; no side effect |
| D15 | Unsupported type | I/O/message-like TLP or unclaimed config BDF | Error 4; no completion |
| D16 | Bad length | Zero, >32, MRd with payload | Error 3; no side effect |
| D17 | MWr size mismatch | Declared and actual lengths differ | Error 3; no memory update |
| D18 | Unaligned address | Address bits `[1:0] != 0` | Error 3 |
| D19 | Partial BE | First or last BE not full | Error 7 |
| D20 | Missing SOP | Start with non-SOP beat | Error 1; no request execution |
| D21 | Mid-packet SOP | Assert SOP before prior EOP | Error 1 and deterministic recovery |
| D22 | Oversized packet | More beats than buffer depth | Error 2; drain to EOP; recover |
| D23 | Reset in flight | Reset during RX and TX | Clean restart; no stale completion |
| D24 | Memory unknown | Read unwritten location | Scoreboard treats data as unknown, not zero |
| D25 | Back-to-back traffic | Repeated writes/reads with random gaps | No cross-request state corruption |
| D26 | CfgRd0 identity | Read ID, Class/Revision and Header | Correct register values and one-DW CplD metadata |
| D27 | CfgWr0 Command | Byte-enabled writes with MSE/BME values | Only implemented Command bits change |
| D28 | Read-only config | Write Device/Vendor ID | ID readback remains unchanged |
| D29 | BAR sizing | Write all ones, read BAR0, then program base | Read `0xFFFF_FF00`, then exact aligned base |
| D30 | Config routing | Use a different BDF or extended register | Error 4; no completion or state change |
| D31 | Config malformed | Bad Length, packet size or byte enables | Correct local error; no completion |
| D32 | Config reset | Reset after enumeration | BAR0/Command clear; reprogramming restores memory access |
| D33 | Data Link InitFC | Exchange InitFC1/InitFC2, then UpdateFC | Both ends activate; exact cumulative CplH/CplD values propagate |
| D34 | Sequence/LCRC/ACK | Send a normal TLP between Data Link instances | Correct payload, next sequence and retry purge; no LCRC error |
| D35 | DLL receive stall | Stall TL RX at first DWORD | Valid/SOP/data remain stable until acceptance |
| D36 | Cumulative ACK | Suppress two ACKs, then ACK a third TLP | One cumulative ACK releases all three retry entries |
| D37 | LCRC replay | Flip an LCRC bit | NAK, one replay, exact-once delivery and ACK purge |
| D38 | Multi-packet replay | Drop two TLPs and expose gap with a third | Future TLP rejected; all three replay and forward exactly once |
| D39 | Retry full | Suppress ACKs for four TLPs and attempt a fifth | Fifth is backpressured; occupancy and next sequence remain bounded |
| D40 | Duplicate | Inject the same raw sequence/LCRC frame twice | Two ACKs, one TL delivery, no extra RX sequence advance |
| D41 | Future sequence | Inject sequence 1 while expecting 0 | NAK last-good sequence, no delivery, then sequence 0 succeeds |
| D42 | Integrated enumeration | Send CfgWr0 BAR0/Command through Data Link | Internal configuration changes without forced pins |
| D43 | Integrated CfgRd0 | Read Device/Vendor ID through Data Link | CplD headers/payload and outbound sequence/LCRC pass |
| D44 | Integrated memory | Write/read four DWORDs through Data Link | Posted data commits and CplD returns exact payload |
| D45 | Integrated corruption | Corrupt MRd, retransmit it, stall CplD link | NAK/no premature CplD, exact-once retry, stable outbound stall |
| D46 | PCS training | Connect two PCS instances bidirectionally | COM alignment, complete TS1/TS2 fields, abstract LTSSM reaches L0 |
| D47 | PCS framing | Send one raw Data Link frame through 8b/10b | STP/END, byte ordering, SOP/EOP and halfwords match |
| D48 | PCS backpressure | Stall the receiving Data Link interface | Output valid/SOP/EOP/data remain stable; no overflow |
| D49 | Consecutive PCS frames | Send two frames after an earlier transfer | Exact boundaries and payload; no idle-data leakage into frames |
| D50 | PCS code-error recovery | Inject an invalid 10-bit code | Error count, loss/reacquisition of lock, bidirectional recovery |
| D51 | PCS explicit retrain | Assert retrain, then send another frame | Recovery/L0 sequencing and correct post-recovery traffic |
| D52 | PCS integrated enumeration | Train endpoint/host PCS, then send CfgWr0 | BAR0 and Command update through the complete TL/DLL/PCS path |
| D53 | PCS integrated CfgRd0 | Read Device/Vendor ID through PCS | CplD fields, payload, sequence and LCRC pass |
| D54 | PCS integrated memory | Write/read four DWORDs through PCS | Posted commit and exact CplD readback |
| D55 | PCS integrated corruption | Corrupt MRd LCRC, retransmit and stall CplD | NAK/replay, exact-once completion, stable PCS RX head |
| D56 | PMA COM/bit order | Transmit the first post-reset COM through the registered channel | External serial bits reconstruct `10'h17c` from code[0] to code[9]; sliding search acquires lock |
| D57 | Serial symbol loopback | Serialize all 256 data symbols and selected controls | Received code groups equal the accepted source queue without duplicates or omissions |
| D58 | Channel faults/realignment | Insert one bit and flip one bit, then request realignment | Both counters advance once; repeated COM produces a new lock acquisition |
| D59 | Post-realignment data | Drain on known data, then send directed symbols and COMs | Exact post-recovery serial data with no pipeline residue in the scoreboard |
| D60 | Serial endpoint traffic | Train through two channels; enumerate, read/write and corrupt/replay MRd | Configuration, CplD fields/payload, NAK/replay, LCRC and sequences match earlier integrated tests |
| D61 | Serial bit-error recovery | Flip one host-to-endpoint serial bit | PCS error count advances, PMA relocks, both ends retrain, InitFC restarts and tagged read completes |
| D62 | Serial bit-slip recovery | Insert one idle-stream bit, then explicitly realign/retrain | Slip count and PMA relock advance; no universal autonomous-slip claim; fresh sequence-zero CplD passes |

The current regression contains 53 directed test groups: 19 Transaction Layer, 9 standalone Data Link, 4 Data Link-integrated, 6 standalone PCS, 4 PCS-integrated, 5 standalone PMA/channel and 6 serial-integrated tests. The separate codec test checks known encodings and exhaustively loops back all 256 data symbols and 12 control symbols in both initial running-disparity states, including directed error cases: 797 checked loopback symbols. The original Transaction Layer scenarios enumerate through CfgWr0 rather than forcing configuration pins. Integrated monitors independently check outbound LCRC and sequence continuity. Remaining scenarios are assignments rather than claimed passing coverage.

## 4. Constrained-random stimulus

Randomize:

- Memory/configuration and read/write selection with legal lengths.
- Configuration register number, BDF and extended-register number.
- BAR hit/miss and boundary-crossing address.
- Requester ID, tag, payload, and byte enables.
- RX inter-beat gaps only where the chosen interface abstraction permits them.
- TX stalls, including stalls at SOP, middle data, and EOP.
- Credit initialization and UpdateFC timing.
- Error type and recovery traffic after each error.

Constraints must separate legal traffic from intentional error injection. Record the seed, test name, and configuration on every failure.

## 5. Reference model and scoreboard

The reference model contains:

- Type 0 identity, Command and BAR0 state, including byte-enable and sizing behavior.
- A sparse associative target-memory array.
- Request validation in specification order.
- Expected posted configuration and memory updates.
- Expected successful memory and configuration CplD packet generation.
- Credit-aware expected-transaction queuing without depending on DUT latency.

Scoreboard checks:

1. Packet presence: no missing or unexpected completion.
2. Packet boundaries: SOP/EOP and total DWORD count.
3. Every header field and payload DWORD.
4. Memory side effects after posted writes.
5. Error code and absence of forbidden side effects.
6. Optional latency statistics, but not a fixed cycle number unless specified.

## 6. Assertions

Minimum assertion set:

- TX stable during backpressure.
- Known control/data on accepted beats.
- Valid error code on `error_valid`.
- RX buffer never written beyond its bounds.
- No credit underflow or wraparound.
- SOP only at a packet start and EOP only for an active packet.
- No TX launch without sufficient reserved credits.
- A posted write never generates a completion.
- State returns to RX after TX EOP or a drained error packet.
- Data Link TL/link/DLLP outputs remain stable during backpressure.
- Retry occupancy never exceeds `RETRY_DEPTH`, and `link_active` implies `dl_up`.
- Cover ACK, NAK, replay, LCRC error, duplicate, future sequence and retry-full events.
- PCS Data Link-facing outputs remain stable during backpressure; link-up implies L0 and COM alignment.
- Cover Detect/Polling/Configuration/L0/Recovery, framed starts/ends, PCS stalls, code errors and disparity errors.
- PMA code-valid implies serial lock; locked offset is zero; realign clears lock/valid and lock acquisitions increment the lock count exactly once.
- Cover initial/repeated lock, displaced COM search, explicit/error-driven realignment, bit errors, bit slips and post-recovery transfers.

The supplied Transaction Layer, Data Link, PCS and PMA SVA files are starters, not complete sign-off coverage.

## 7. Functional coverage

Cover:

- Request type and legal/illegal Fmt/Type combinations.
- Configuration register number, BDF match/mismatch, First BE and read/write direction.
- BAR sizing state and programmed base; Command MSE/BME values.
- Length bins: 1, 2–4, 5–16, 32, zero, and above maximum.
- BAR hit/miss, first-address hit, and end-address crossing.
- Full/partial/invalid byte enables.
- Every error code and recovery into a subsequent legal request.
- RX and TX stalls at different packet positions.
- CplH-only and CplD-only starvation, plus simultaneous UpdateFC/consumption.
- Crosses of request type × length × BAR result and error × previous/next state.
- Data Link DLLP type, sequence value, retry occupancy, replay/error events and link/TL stalls.
- Cross retry occupancy with replay to distinguish initial transmission from recovery.
- Every codec data/control symbol in both initial RD states, invalid K, invalid code and disparity violation.
- LTSSM state, COM alignment, STP/END and SOP/EOP positions, PCS backpressure and each PCS error counter.
- Cross LTSSM state with alignment and packet traffic to expose stale lock or framing state.
- PMA lock/valid states, zero/displaced search offsets, first/repeated acquisition, explicit versus PCS-error realignment, channel faults and post-recovery traffic.

Do not mark a legitimate scenario as illegal merely to make coverage easier. Review the supplied coverage example and adapt it to your actual stimulus and supported features.

## 8. Regression and exit criteria

- Run all directed tests on every RTL change.
- Run at least 100 random seeds after the scoreboard is stable; increase only if useful.
- No unresolved scoreboard mismatches or assertion failures.
- All planned functional bins hit or explicitly waived with a written reason.
- Review statement, branch, condition, toggle, and FSM coverage; investigate holes rather than targeting a number blindly.
- Run lint and synthesis after functional closure.
- Archive seed list, simulator/tool versions, pass log, coverage summary, and known limitations.
