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
| D15 | Unsupported type | Configuration/IO/message-like TLP | Error 4; no completion |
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

D02–D11 and selected error cases are represented by the supplied baseline; implement the remainder as assignments rather than claiming they already pass.

## 4. Constrained-random stimulus

Randomize:

- Read/write selection and legal length.
- BAR hit/miss and boundary-crossing address.
- Requester ID, tag, payload, and byte enables.
- RX inter-beat gaps only where the chosen interface abstraction permits them.
- TX stalls, including stalls at SOP, middle data, and EOP.
- Credit initialization and UpdateFC timing.
- Error type and recovery traffic after each error.

Constraints must separate legal traffic from intentional error injection. Record the seed, test name, and configuration on every failure.

## 5. Reference model and scoreboard

The reference model contains:

- BAR configuration and a sparse associative target-memory array.
- Request validation in specification order.
- Expected posted-memory updates.
- Expected successful CplD packet generation.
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

The supplied SVA file is a starter, not complete sign-off coverage.

## 7. Functional coverage

Cover:

- Request type and legal/illegal Fmt/Type combinations.
- Length bins: 1, 2–4, 5–16, 32, zero, and above maximum.
- BAR hit/miss, first-address hit, and end-address crossing.
- Full/partial/invalid byte enables.
- Every error code and recovery into a subsequent legal request.
- RX and TX stalls at different packet positions.
- CplH-only and CplD-only starvation, plus simultaneous UpdateFC/consumption.
- Crosses of request type × length × BAR result and error × previous/next state.

Do not mark a legitimate scenario as illegal merely to make coverage easier. Review the supplied coverage example and adapt it to your actual stimulus and supported features.

## 8. Regression and exit criteria

- Run all directed tests on every RTL change.
- Run at least 100 random seeds after the scoreboard is stable; increase only if useful.
- No unresolved scoreboard mismatches or assertion failures.
- All planned functional bins hit or explicitly waived with a written reason.
- Review statement, branch, condition, toggle, and FSM coverage; investigate holes rather than targeting a number blindly.
- Run lint and synthesis after functional closure.
- Archive seed list, simulator/tool versions, pass log, coverage summary, and known limitations.
