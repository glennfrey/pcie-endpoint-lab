# Implementation Notes — Phases 0, 1 and 2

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

## 3. Phase 2 Data Link architecture

### Framing and LCRC

The Data Link captures one complete TL packet into a retry entry, assigning a 12-bit sequence and calculating LCRC over the sequence and TLP halfwords. The stored frame is then serialized unchanged. Separate allocation, transmission and acknowledgment pointers allow multiple outstanding packets while keeping replay independent of new capture.

The receiver delays its running LCRC state by one halfword so the two received LCRC halfwords are excluded from the checked value. It reconstructs DWORDs only after frame size, parity and LCRC checks pass. A one-entry RX frame buffer decouples link reception from TL backpressure.

### Retry and replay scheduling

- `alloc_ptr` identifies the capture slot, `send_ptr` the next initial/replay transmission, and `ack_ptr` the oldest unacknowledged slot.
- `retry_count` tracks all unacknowledged packets; `send_count` tracks packets still requiring initial transmission or replay.
- Cumulative ACK advances `ack_ptr` and reduces outstanding count. NAK reloads `send_ptr` and `send_count` from the first unacknowledged entry.
- ACK/NAK updates are accepted only at bounded scheduling points. In particular, accepting one before a pending packet's first beat prevents a NAK/link-RX deadlock without corrupting retry state.
- New TL capture stops while replay is active or the retry buffer is full. Replay uses the stored sequence and LCRC rather than allocating new sequence numbers.

### Flow-control integration

`pcie_ep_dll_top` connects selected UpdateFC-Cpl values directly to the existing cumulative CplH/CplD limit inputs. InitFC1/InitFC2 must complete before `link_active` permits TL traffic. The validated DLLP sideband deliberately avoids claiming physical DLLP support.

## 4. Verification

Icarus Verilog 11.0 runs 19 original self-checking Transaction Layer tests:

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

Nine standalone Data Link tests use two connected instances and directed fault controls:

1. InitFC1/InitFC2 activation and UpdateFC propagation.
2. Normal sequence assignment, LCRC checking and ACK purge.
3. TL receive-backpressure stability.
4. Cumulative ACK across three outstanding packets.
5. LCRC corruption, NAK and successful exact-once replay.
6. Two lost TLPs followed by a future TLP, three-packet replay and exact-once delivery.
7. Retry-full backpressure without allocating another sequence number.
8. Duplicate ACK repetition without duplicate TL delivery.
9. Raw future-sequence discard/NAK and recovery with the missing TLP.

Four integrated tests enumerate through CfgWr0, return and validate CfgRd0 CplD, commit a four-DWORD posted Memory Write, corrupt a Memory Read, check NAK/no-completion behavior, retransmit the same sequence, validate four-DWORD CplD readback, hold the outbound link under backpressure, and ACK both completions. The outbound monitor independently recalculates LCRC and checks sequence continuity.

Run:

```sh
make test
make lint
make synth
```

## 5. Synthesis comparison

All measurements used Yosys 0.23 with `synth_xilinx -family xc7`, followed by `check` and `stat`. This is generic Xilinx 7-series mapping, not place-and-route results for a selected device.

| Measurement | Initial baseline | Phase 0 | Phase 1 | Phase 2 integrated |
|---|---:|---:|---:|---:|
| Estimated logic cells | 68,722 | 1,403 | 1,469 | 39,995 |
| Total mapped cells | 106,006 | 5,640 | 5,920 | 71,229 |
| Flip-flops | 3,244 | 3,280 | 3,335 | 9,136 |
| Yosys `check` problems | 0 | 0 | 0 | 0 |

The Phase 0 sequential write architecture reduces estimated logic cells by approximately 98% relative to the initial baseline. Phase 1 adds 66 estimated logic cells for the selected configuration functionality.

Flip-flop count remains high because Yosys replaces the packet buffer and target memory with registers. Phase 2 also replaces the RX frame buffer, retry lengths and four complete retry frames with registers. The integrated Data Link alone accounts for 38,567 estimated logic cells; this is a functional educational implementation, not an area-optimized FPGA controller. Variable-indexed asynchronous storage and combinational LCRC selection dominate the added logic. A future architecture pass should investigate synchronous RAM inference, narrower storage scheduling, shared CRC arithmetic, and their interface/timing consequences. The five unique Phase 2 synthesis warnings are these expected memory-to-register replacements.

## 6. Tool status and limitations

- **Icarus Verilog 11.0:** all 19 Transaction Layer, 9 standalone Data Link and 4 integrated test groups pass.
- **Verilator 5.006:** both `pcie_ep_top` and integrated `pcie_ep_dll_top` pass `--lint-only -Wall` without warnings.
- **Yosys 0.23:** generic Xilinx 7-series synthesis completes for both tops; `check` reports zero problems.
- **Functional coverage:** supplied coverage classes are starters; no coverage-closure claim is made.
- **Assertions:** supplied SVA is a starter and has not been used for formal sign-off.
- **Timing:** no Fmax is claimed. A target device, clock constraints and place-and-route timing analysis are required.
- **Protocol:** this remains an educational Transaction/Data Link subset with selected Type 0 configuration and reliability support, not a complete or PCI-SIG-compliant endpoint.
