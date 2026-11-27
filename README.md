# PCIe Endpoint RTL Design and Verification Lab

## 1. Purpose

Build and verify a small **educational Gen1 x1 PCIe endpoint with Transaction, Data Link, PCS and behavioral serial PMA/channel models**. The Transaction Layer accepts CfgRd0/CfgWr0 and aligned 3DW Memory Read/Write TLPs, implements a programmable 256-byte BAR0 and Memory Space Enable, generates successful Completion with Data (CplD) packets, and gates completion transmission using cumulative completion header/data credit limits. The Data Link adds 12-bit sequence numbers, LCRC-protected framing, cumulative ACK, NAK-triggered replay, a bounded retry buffer, and selected InitFC/UpdateFC handling. The PCS adds 8b/10b coding with running disparity, STP/END framing, COM alignment, TS1/TS2 ordered sets, and an abstract LTSSM. Phase 4 adds LSB-first 10-bit serialization, sliding-window COM acquisition, a full-duplex testbench channel, bit-error/slip injection, error-driven realignment, and serial end-to-end recovery traffic.

This is **not a complete PCIe controller** and not a claim of PCI-SIG compliance. DLLP CRC-16/wire encoding, a replay timer, Posted/Non-Posted flow-control classes, physical DLLP ordered sets, analog CDR/electrical behavior, SKP scheduling, 128b/130b coding, specification-complete LTSSM behavior, PCIe capability structures, ordering rules, and UR/CRS error-completion behavior remain outside the current model. The behavioral PMA is not a hardware transceiver; a serial bit slip that creates no code/disparity error is not guaranteed to be detected autonomously.

## 2. Relationship to the VLSI for All course

The public VLSI for All page identifies its **Advanced PCIe Course** and shows the Transaction, Data Link, and Physical Layers. Its indexed public description also identifies **Module 6: PCIe Verification & Debug** and verification using **UVM/VIPs**. The full module list was not visible on the public page when this lab was created.

Therefore, this is an **original course-aligned project**, not copied course material and not a claim to reproduce the full paid syllabus. Use the exact module order in your enrolled course to reorder the learning stages if needed.

Public course page: https://vlsiforall.in/web/Course/course_details_test?id=36882

## 3. Learning outcomes

### RTL design

- Translate packet-field specifications into synthesizable SystemVerilog.
- Design streaming ready/valid interfaces with correct SOP/EOP framing.
- Partition receive, decode, target-memory, completion, and credit-control logic.
- Handle backpressure without losing or changing data.
- Implement Type 0 configuration registers, BAR sizing/programming and Command control.
- Implement BAR matching, request-length checks and target-memory behavior.
- Add sequence/LCRC framing, cumulative ACK, NAK replay and bounded retry storage.
- Bring up selected completion-credit InitFC1/InitFC2/UpdateFC exchanges.
- Implement 8b/10b disparity, COM/TS1/TS2 handling and STP/END symbol framing.
- Model LSB-first serial transmission, sliding COM acquisition and channel faults.
- Reason about buffering, packet bounds, Fmax, area and reset behavior.

### Design verification

- Convert a specification into a traceable verification plan.
- Build drivers, monitors, a reference model, and a scoreboard.
- Write directed and constrained-random tests.
- Add SVA for interface invariants and debug with waveforms.
- Measure functional and code coverage and close real coverage holes.
- Migrate the directed environment into a layered UVM testbench.

## 4. Architecture

`pcie_ep_pma_top` is the integrated Phase 4 top level with one serial RX/TX bit per `bit_clk`. `pcie_ep_pcs_top` remains the Phase 3 top with a 10-bit symbol interface, `pcie_ep_dll_top` remains the Phase 2 16-bit link top, and `pcie_ep_top` remains usable standalone for the original 32-bit Transaction Layer regression.

```text
serial RX/TX                  ┌───────────────┐
one bit per bit_clk           │ Behavioral PMA│
                              │ 10-bit ↔ serial│
                              │ sliding COM   │
                              └──────┬────────┘
10-bit code-group RX/TX       ┌──────▼────────┐
one symbol per clk            │ PCS           │
                              │ 8b/10b + RD   │
                              │ COM/TS1/TS2   │
                              │ STP...END     │
                              └──────┬────────┘
                                     │ 16-bit SOP/EOP streams
                         validated DLLP sideband
                    ACK/NAK + selected InitFC/UpdateFC
                                      │
                              ┌──────▼───────┐
sequence + TLP halfwords + LCRC│ Data Link    │
                              │ retry/replay │
                              └──────┬───────┘
                                     │ 32-bit ready/valid TLPs
                              ┌──────▼───────┐
                              │ Transaction  │
                              │ Layer endpoint│
                              └──────────────┘

Transaction Layer internals:

                 RX TLP stream                      TX TLP stream
              valid/ready/sop/eop                valid/ready/sop/eop
                      │                                   ▲
                      ▼                                   │
              ┌──────────────┐                     ┌──────────────┐
              │ Packet buffer│                     │ CplD transmit│
              │ + framing    │                     │ serializer   │
              └──────┬───────┘                     └──────▲───────┘
                     ▼                                    │
              ┌──────────────┐                     ┌──────────────┐
              │ Memory/Cfg0  │                     │ Credit gate  │
              │ decode/check │                     │ CplH + CplD  │
              └──────┬───────┘                     └──────▲───────┘
                     │                                    │
             ┌───────┴────────┐                           │
             ▼                ▼                           │
      ┌─────────────┐  ┌──────────────┐                   │
      │ Type 0 cfg  │  │ BAR0 + 256 B │───────────────────┘
      │ Command/BAR0│  │ target memory│     read data
      └─────────────┘  └──────────────┘
```

Two independent `pcie_serial_channel_behavioral` instances form the full-duplex serial testbench link. Each has one-bit registered latency and directed bit-error/slip controls. The PMA expects ten bit-clock periods per symbol clock and uses a request toggle between the two simulation clock domains; it does not model an analog CDR or arbitrary clock-ratio CDC.

The model uses one packet buffer and processes one request at a time. After validating a posted memory write, a `COMMIT_WRITE` state commits one DWORD per cycle into target memory. This intentionally trades write latency for a simple single-write-port memory architecture instead of creating a large variable-indexed multi-write mux. Configuration writes update selected Command/BAR bits and produce no completion; configuration reads use the same credit-gated CplD path as memory reads. Correctness and verification come before pipelining or performance optimization.

## 5. Baseline feature boundary

| Feature | Current behavior |
|---|---|
| Type 0 Configuration Read | Single BDF, legacy 256-byte space; returns one-DWORD CplD |
| Type 0 Configuration Write | Posted; selected Command/BAR0 bits honor First BE; read-only registers ignore writes |
| Identity/layout registers | Device/Vendor ID, Command/Status, Class/Revision and zeroed Type 0 Header register |
| Command | Memory Space Enable gates memory traffic; Bus Master Enable is stored but otherwise unused |
| Memory Read, 3DW header | Supported; successful read returns CplD |
| Memory Write, 3DW header with data | Supported; posted, no completion |
| Memory length | 1–32 DW, aligned addresses only |
| Memory byte enables | Full DW enables only; Last BE is zero for 1-DW requests and full for multi-DW requests |
| BAR0 | 32-bit non-prefetchable 256-byte BAR; all-ones sizing read returns `0xFFFF_FF00`; programmable base and first/last-address checks |
| Target memory | 256 bytes, initialized by writes rather than reset; validated writes commit one DW per cycle |
| Completion | Successful CplD with requester ID, tag, byte count and lower address; configuration completions use one DW, byte count 4 and lower address 0 |
| Flow control | Cumulative CplH/CplD limits, 16-byte data-credit units and a completion credit gate; DLLP transport is abstracted |
| Errors | One-cycle local error code for malformed/unsupported requests and configuration/address errors |
| Backpressure | RX ready deasserts while processing; TX holds beats stable while stalled |
| Other TLP types and BDFs | Detected as unsupported; dropped with a local error pulse |
| UR/CRS completions | Not implemented; rejected requests are dropped rather than answered with error completions |

### Data Link feature boundary

| Feature | Current behavior |
|---|---|
| Link framing | 16-bit halfwords: 12-bit sequence in a zero-extended field, TLP high/low halfwords, then complemented 32-bit LCRC |
| LCRC | Polynomial `0x04C11DB7`, initialized to `0xFFFF_FFFF`; checked over sequence and TLP |
| Sequence | 12-bit modulo-4096 counters; expected packets advance once |
| ACK | Cumulative; frees all retry slots through the acknowledged sequence |
| NAK/replay | Replays complete stored frames from `AckNak_Seq_Num + 1`; no replay timer |
| Retry storage | Four entries by default; complete frames retained until ACK; new TL packets backpressured when full |
| Duplicate/future RX | Duplicates are ACKed without another TL delivery; future packets are discarded and NAKed |
| Flow control | Selected CplH/CplD InitFC1, InitFC2 and cumulative UpdateFC sideband messages |
| DLLP transport | Abstract validated sideband only; no DLLP CRC-16 or physical DLLP framing |

### PCS feature boundary

| Feature | Current behavior |
|---|---|
| Gen1 coding | One x1 10-bit code group per clock; 8b/10b encode/decode and running disparity |
| Codec coverage | All 256 data and 12 control symbols, legal alternate encodings, invalid-code and disparity reporting |
| TLP framing | STP (K27.7), existing sequence/TLP/LCRC bytes in low-byte-first order, END (K29.7) |
| Alignment | Valid COM (K28.5) acquires symbol lock; errors drop lock until another COM |
| Training | 16-symbol TS1/TS2 ordered sets; abstract Detect/Polling/Configuration/L0/Recovery sequencing |
| PCS backpressure | 80-halfword receive FIFO preserves SOP/EOP/data and holds one maximum Phase 2 frame |
| Physical non-goals | Serial behavior is supplied by Phase 4; no electrical idle, SKP scheduling or physical DLLPs |

### Behavioral PMA/channel feature boundary

| Feature | Current behavior |
|---|---|
| Serialization | Ten-bit code groups emitted LSB first, with one request per symbol clock and ten bit-clock periods per code |
| COM acquisition | Every incoming bit position is searched while unlocked for either legal K28.5 encoding; complete code groups follow at ten-bit boundaries |
| Full-duplex channel | Two independent one-direction models in the integrated testbench, each with one-bit registered latency |
| Fault injection | Bit-error XOR and one-bit insertion by repeating a channel output sample; both injections are counted |
| Realignment | Explicit request, PCS retrain, or a change in PCS code/disparity error counters; repeated TS1 COM symbols reacquire lock |
| Recovery limitation | An idle-stream slip may remain legal at 8b/10b; explicit realign/retrain is tested for that case rather than claiming universal autonomous slip detection |
| Physical non-goals | No analog CDR, jitter/equalization, electrical signaling, hardware transceiver, interoperability or compliance claim |

## 6. Project files

```text
pcie-endpoint-lab/
├── Makefile
├── README.md
├── docs/
│   ├── specification.md
│   ├── verification_plan.md
│   ├── implementation.md
│   └── bug_log.md
├── rtl/
│   ├── pcie_ep_top.sv
│   ├── pcie_data_link.sv
│   ├── pcie_ep_dll_top.sv
│   ├── pcie_8b10b_encoder.v
│   ├── pcie_8b10b_decoder.v
│   ├── pcie_pcs.sv
│   ├── pcie_ep_pcs_top.sv
│   ├── pcie_pma_behavioral.sv
│   ├── pcie_serial_channel_behavioral.sv
│   └── pcie_ep_pma_top.sv
├── tb/
│   ├── tb_pcie_ep.sv
│   ├── tb_pcie_data_link.sv
│   ├── tb_pcie_ep_dll.sv
│   ├── tb_pcie_8b10b.sv
│   ├── tb_pcie_pcs.sv
│   ├── tb_pcie_ep_pcs.sv
│   ├── tb_pcie_pma.sv
│   ├── tb_pcie_ep_pma.sv
│   ├── pcie_ep_coverage.sv
│   ├── pcie_data_link_coverage.sv
│   ├── pcie_pcs_coverage.sv
│   └── pcie_pma_coverage.sv
└── formal/
    ├── pcie_ep_sva.sv
    ├── pcie_data_link_sva.sv
    ├── pcie_pcs_sva.sv
    └── pcie_pma_sva.sv
```

## 7. Run the regressions

Requirements: Icarus Verilog 11/12 or another SystemVerilog simulator and `make`.

```sh
cd pcie-endpoint-lab
make test
```

Expected result:

```text
TEST 1: MWr followed by MRd/CplD
TEST 2: TX backpressure
TEST 3: completion credit gate and UpdateFC
TEST 4: BAR miss
TEST 5: malformed write length
TEST 6: Memory Space Enable
TEST 7: overflow-at-EOP recovery
TEST 8: 16-DW sequential write and read
TEST 9: end-address BAR crossing
TEST 10: unaligned read address
TEST 11: invalid single-DW Last BE
TEST 12: missing-SOP error and recovery
TEST 13: reset during stalled TX
TEST 14: Type 0 configuration reads and completion metadata
TEST 15: BAR0 sizing and base-address programming
TEST 16: Command byte enables and read-only registers
TEST 17: Type 0 BDF routing mismatch
TEST 18: Memory Space Enable protects posted-write data
TEST 19: malformed Configuration Read requests
PASS: all directed tests passed
...
PASS: all Data Link directed tests passed
...
PASS: all integrated Data Link endpoint tests passed
...
ALL 8B/10B TESTS PASSED (797 loopback symbols)
...
PASS: all PCS directed tests passed
...
PASS: all integrated PCS endpoint tests passed
...
PASS: all behavioral PMA/channel directed tests passed
...
PASS: all integrated serial endpoint tests passed
```

Run subsets with `make test-tl`, `make test-data-link`, `make test-integrated`, `make test-codec`, `make test-pcs`, `make test-pcs-integrated`, `make test-pma`, or `make test-pma-integrated`. The Data Link regression uses two connected Data Link instances with ACK suppression, frame loss, LCRC corruption and raw duplicate/future-sequence injection. The PCS regression connects two trained PCS instances and tests framing, backpressure, code-error recovery and retraining. The PMA regression directly checks COM bit order, arbitrary-offset acquisition, 256 data symbols plus controls, fault injection, realignment and post-recovery data. The integrated regressions enumerate the endpoint and check configuration/memory traffic; the Phase 4 version runs the complete path through a full-duplex link formed by two serial channels, including LCRC replay and recovery after serial faults.

Additional reproducible checks:

```sh
make lint   # Verilator, warning-clean RTL
make synth  # TL + integrated DLL + integrated PCS/PMA; writes sim/yosys-*.log reports
```

The included GitHub Actions workflow runs the same test, lint and synthesis targets on every push and pull request.

See `docs/implementation.md` for tool versions, measured synthesis results and limitations. No Fmax is claimed because no constrained place-and-route timing analysis has been run.

`formal/*_sva.sv` and `tb/*_coverage.sv` require a simulator with SVA/covergroup support; Icarus is used only for the directed regressions. The supplied assertions and coverage classes are starters and are not evidence of coverage closure.

## 8. Suggested six-stage learning plan

### Stage 1 — Specification and packet model

- Draw the 3DW MRd, MWr, CfgRd0, CfgWr0 and CplD headers field by field.
- Write a software packet builder/parser plus golden configuration and target-memory models.
- Create a traceability table from every requirement to at least one test.
- Explain why MWr is posted and MRd requires a completion.

**Exit:** you can hand-decode every DWORD in the first directed test.

### Stage 2 — RX and target-memory RTL

- Review the packet buffer and SOP/EOP handling.
- Review the explicit rejection of mid-packet SOP and missing SOP cases, then add directed tests for both.
- Replace the monolithic module with `rx_engine`, `target_memory`, and `tx_engine` if desired.
- Add reset and overflow waveforms to your design review.

**Exit:** all baseline tests still pass after any refactoring.

### Stage 3 — Completion and flow-control RTL

- Verify the completer ID, requester ID, tag, byte count, and lower address.
- Exercise zero header credits and insufficient data credits independently.
- Verify cumulative UpdateFC limits, modular wrap behavior and independent simultaneous update/consumption.
- Measure the read-to-completion latency distribution.

**Exit:** no completion launches until both required credit types are available.

### Stage 4 — Verification environment

- Split the testbench into transaction, driver, monitor, reference model, scoreboard, and coverage components.
- Add constrained-random length, address, tag, payload, and stall generation.
- Ensure the scoreboard checks packet content, packet boundaries, and unexpected/missing completions.
- Bind the supplied SVA and add assertions for buffer bounds and credit underflow.

**Exit:** a seeded regression produces repeatable failures and a coverage report.

### Stage 5 — UVM migration

- Create `pcie_tlp_item`, `pcie_rx_driver`, `pcie_tx_monitor`, `pcie_agent`, `pcie_scoreboard`, `pcie_env`, and `pcie_base_test`.
- Use analysis ports/exports for monitor-to-scoreboard and monitor-to-coverage connections.
- Put packet generation in sequences and stall behavior in response/driver sequences.
- Use a configuration object for BAR, credit initialization, and maximum length.

**Exit:** directed and random UVM tests reuse the same scoreboard and coverage.

### Stage 6 — Extensions and closure

Choose one RTL extension and one DV extension:

- RTL: partial byte enables, 4DW addresses, UR/CRS completion handling, multiple outstanding reads using tags, or a separate DLL replay buffer.
- DV: protocol-error injection, coverage closure, formal properties, or a synthesizable FPGA demonstrator with a documented host-side limitation.
- Run lint and synthesis; record Fmax, LUT/FF or cell area, and critical path.
- Close or justify every coverage hole and document remaining non-compliance.

**Exit:** reproducible regression, synthesis report, coverage summary, and a short design/verification document.

## 9. Data Link and Physical Layer follow-on labs

Phase 2 implements the selected Data Link replay and completion-credit initialization labs. Phase 3 adds the Gen1 x1 8b/10b PCS, TS1/TS2 and abstract LTSSM lab. Phase 4 adds the behavioral serial PMA/channel, alignment/fault injection and serial end-to-end recovery lab. Remaining follow-on work:

1. **Data Link hardening:** replay timer, DLLP CRC-16/wire encoding, Posted/Non-Posted flow-control classes, additional sequence-wrap and malformed-framing tests.
2. **PCS hardening:** physical DLLP ordered sets, SKP/clock compensation, broader framing-error tests and specification-complete LTSSM rules.
3. **Storage/timing optimization:** replace asynchronously indexed register arrays where appropriate and evaluate synchronous RAM inference, Fmax and device utilization.
4. **PMA robustness:** add randomized fault positions, explicit loss-of-lock policies and broader clock/reset tests without presenting the behavioral model as an analog CDR.

## 10. Portfolio acceptance criteria

Publish only what you personally implemented and can explain. A strong repository contains:

- A precise scope/non-scope statement.
- A block diagram and field-level packet specification.
- RTL with no unintended latches or out-of-bounds accesses.
- A self-checking scoreboard, meaningful assertions, and functional coverage.
- Seeded regression instructions and a saved passing log.
- Synthesis/timing results with tool, version, constraints, and target device.
- A bug log containing at least three real bugs, root causes, and fixes.
- An explicit list of unsupported PCIe behavior.

Do not call the design “PCIe compliant,” do not invent UVM coverage if you only ran directed tests, and do not publish performance numbers without the corresponding report.
