# Implementation Notes — Phases 0 and 1

## 1. Phase 0 design changes

### Sequential posted-write commit

The initial baseline could write up to 32 DWORDs into target memory in one clock using a variable-indexed loop. That described a multi-write memory and synthesized into large decoder/mux structures.

The revised design validates the complete request, enters `COMMIT_WRITE`, and writes one DWORD per cycle. RX remains backpressured until the commit completes. This increases posted-write latency by approximately `Length` cycles but creates a simple single-write-port architecture.

### Credit accounting

- One completion consumes one CplH credit.
- Completion data consumption is `ceil(Length/4)` CplD credits, using 16-byte data-credit units.
- UpdateFC inputs carry cumulative credit limits rather than incremental credit additions.
- Independent limit and consumption counters support simultaneous updates and consumption.
- DLLP transport and flow-control initialization sequencing remain outside this Transaction Layer model.

### Validation and reset

- Single-DW requests require Last BE = `4'h0`; multi-DW requests require Last BE = `4'hF` in this full-DW-only memory subset.
- BAR checking uses the first and last byte addresses.
- RX/TX interface outputs are gated during asynchronous reset.

## 2. Phase 1 configuration architecture

Phase 1 replaces testbench-forced configuration inputs with internal Type 0 configuration state. The external `cfg_*` signals are now read-only visibility outputs.

### Request handling

- CfgRd0 and CfgWr0 share the existing packet buffer, validation, completion and credit-control paths.
- A configuration read latches the selected register into `cpl_cfg_data` and returns a one-DWORD CplD. A separate `cpl_is_cfg` flag prevents the TX serializer from treating configuration payload as target-memory data.
- A configuration write enters `CFG_WRITE`, updates only implemented writable bits and returns to RX without a completion.
- Memory requests use the internally programmed BAR0 and Memory Space Enable values.

### Configuration state

- Device/Vendor ID, Class/Revision and Header registers are read-only.
- Command implements Memory Space Enable and Bus Master Enable; the latter is stored but otherwise unused.
- BAR0 stores bits `[31:8]` and hardwires bits `[7:0]` to zero. Writing all ones therefore produces the required `0xFFFF_FF00` sizing readback without a separate sizing mode register.
- Command and BAR writes honor First BE. Read-only and unimplemented registers ignore writes.
- The endpoint claims only its parameterized BDF and the legacy 256-byte configuration space. Other routes and nonzero extended-register numbers are rejected locally.
- Reset clears BAR0 and Command state. Existing memory contents are retained, and the regression reprograms configuration after reset.

### Deliberate error-model limitation

Rejected requests still produce only a local debug error pulse. Correct Unsupported Request and Configuration Request Retry Status completion behavior is not implemented. This limitation is particularly important for disabled-memory reads and configuration accesses to an unclaimed BDF; the current model must not be described as a complete enumeration solution.

## 3. Verification

Icarus Verilog 11.0 runs 19 self-checking directed tests:

1. Memory Write followed by Memory Read/CplD
2. TX backpressure stability
3. Completion credit gate and cumulative UpdateFC
4. BAR miss
5. Malformed write length
6. Memory Space Enable controlled through CfgWr0
7. Overflow-at-EOP recovery
8. 16-DW sequential write and read
9. End-address BAR crossing
10. Unaligned read address
11. Invalid single-DW Last BE
12. Missing-SOP error and recovery
13. Reset during stalled TX, followed by configuration reprogramming
14. Type 0 identity/layout reads and completion metadata
15. BAR0 all-ones sizing and base-address programming
16. Command byte enables and read-only ID protection
17. Type 0 BDF routing mismatch and recovery
18. Disabled posted-write rejection without memory corruption
19. Malformed Configuration Read handling and recovery

The original 13 scenarios remain in the regression. Their initialization and reset recovery now use Configuration Write TLPs, so they exercise Phase 1 rather than bypassing it.

Run:

```sh
make test
make lint
make synth
```

## 4. Synthesis comparison

All measurements used Yosys 0.23 with `synth_xilinx -family xc7`, followed by `check` and `stat`. This is generic Xilinx 7-series mapping, not place-and-route results for a selected device.

| Measurement | Initial baseline | Phase 0 | Phase 1 |
|---|---:|---:|---:|
| Estimated logic cells | 68,722 | 1,403 | 1,469 |
| Total mapped cells | 106,006 | 5,640 | 5,920 |
| Flip-flops | 3,244 | 3,280 | 3,335 |
| Yosys `check` problems | 0 | 0 | 0 |

The Phase 0 sequential write architecture reduces estimated logic cells by approximately 98% relative to the initial baseline. Phase 1 adds 66 estimated logic cells for the selected configuration functionality.

Flip-flop count remains high because Yosys still replaces the packet buffer and target memory with registers. The two synthesis warnings are exactly those memory-to-register replacements. A future memory-architecture pass should investigate synchronous RAM inference and its interface/timing consequences.

## 5. Tool status and limitations

- **Icarus Verilog 11.0:** all 19 directed tests pass.
- **Verilator 5.006:** `pcie_ep_top` passes `--lint-only -Wall` without warnings.
- **Yosys 0.23:** generic Xilinx 7-series synthesis completes; `check` reports zero problems.
- **Functional coverage:** supplied coverage classes are starters; no coverage-closure claim is made.
- **Assertions:** supplied SVA is a starter and has not been used for formal sign-off.
- **Timing:** no Fmax is claimed. A target device, clock constraints and place-and-route timing analysis are required.
- **Protocol:** this remains an educational Transaction Layer subset with selected Type 0 configuration support, not a complete or PCI-SIG-compliant endpoint.
