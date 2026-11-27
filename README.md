# PCIe Endpoint RTL Design and Verification Lab

## 1. Purpose

Build and verify a small **PCIe transaction-layer endpoint target with selected Type 0 configuration support**. The current model accepts CfgRd0/CfgWr0 and aligned 3DW Memory Read/Write TLPs, implements a programmable 256-byte BAR0 and Memory Space Enable, generates successful Completion with Data (CplD) packets, and gates completion transmission using cumulative completion header/data credit limits.

This is an educational transaction-layer model, **not a complete PCIe controller** and not a claim of PCI-SIG compliance. The physical layer, SerDes, 8b/10b or 128b/130b coding, LTSSM, full Data Link Layer, PCIe capability structures, ordering rules, and UR/CRS error-completion behavior remain outside the current model.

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
- Reason about buffering, packet bounds, Fmax, area and reset behavior.

### Design verification

- Convert a specification into a traceable verification plan.
- Build drivers, monitors, a reference model, and a scoreboard.
- Write directed and constrained-random tests.
- Add SVA for interface invariants and debug with waveforms.
- Measure functional and code coverage and close real coverage holes.
- Migrate the directed environment into a layered UVM testbench.

## 4. Architecture

```text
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
│   └── pcie_ep_top.sv
├── tb/
│   ├── tb_pcie_ep.sv
│   └── pcie_ep_coverage.sv
└── formal/
    └── pcie_ep_sva.sv
```

## 7. Run the baseline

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
```

Additional reproducible checks:

```sh
make lint   # Verilator, warning-clean RTL
make synth  # Yosys generic Xilinx 7-series synthesis; writes sim/yosys-xilinx.log
```

The included GitHub Actions workflow runs the same test, lint and synthesis targets on every push and pull request.

See `docs/implementation.md` for tool versions, measured synthesis results and limitations. No Fmax is claimed because no constrained place-and-route timing analysis has been run.

`formal/pcie_ep_sva.sv` and `tb/pcie_ep_coverage.sv` require a simulator with SVA/covergroup support; Icarus is used only for the directed baseline. The supplied assertions and coverage classes are starters and are not evidence of coverage closure.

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

Do not hide these large topics inside the endpoint baseline. Build them separately:

1. **Data Link replay lab:** sequence numbers, LCRC checking through a reference model, ACK/NAK, retry buffer, replay, and flow-control DLLPs.
2. **Flow-control initialization lab:** InitFC1/InitFC2/UpdateFC exchange and credit-state verification.
3. **LTSSM lab:** an abstract LTSSM with Detect, Polling, Configuration, L0, Recovery, Disabled, and Reset transitions; verify state sequencing rather than electrical signaling.
4. **Integration lab:** connect TL, DLL, and an abstract PHY interface; run end-to-end packet replay and link-recovery scenarios.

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
