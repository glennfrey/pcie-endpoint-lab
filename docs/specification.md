# Endpoint, Educational Data Link, PCS and Behavioral PMA Specification

## 1. Scope

The Transaction Layer is a single-function, single-VC educational endpoint target operating on 32-bit TLP stream interfaces. It supports selected Type 0 Configuration Read/Write requests, aligned 32-bit-address 3DW Memory Read/Write requests, and successful Completion with Data (CplD) responses.

`pcie_ep_dll_top` adds the educational Data Link described in Section 12 and exposes 16-bit link streams plus a validated DLLP sideband. `pcie_ep_pcs_top` adds the Gen1 x1 PCS described in Section 13 and exposes one 10-bit code group per clock in each direction. `pcie_ep_pma_top` adds the behavioral serializer/deserializer in Section 14 and exposes one serial bit per `bit_clk` in each direction. `pcie_ep_top` remains the standalone 32-bit Transaction Layer top.

The design is not a complete PCIe controller and makes no claim of PCI-SIG compliance.

## 2. Stream protocol

Both interfaces use `valid`, `ready`, `sop`, `eop`, and 32-bit `data`.

- A transfer occurs only when `valid && ready` at a rising clock edge.
- `sop` marks the first header DWORD and `eop` marks the last packet DWORD.
- The transmitter must hold `valid`, `data`, `sop`, and `eop` stable during a stalled beat.
- After accepting SOP, the DUT reserves buffer space through EOP or enters the bounded overflow/drop path.
- Packets cannot be interleaved on either interface.
- One request is processed at a time; RX is backpressured during decode, write commit, credit wait and completion transmission.

## 3. Memory request rules

### Request DW0

- `Fmt[31:29]`: `000` for MRd, `010` for MWr.
- `Type[28:24]`: `00000` for Memory.
- `Length[9:0]`: 1 through 32 DW.
- Other fields are ignored by this subset and must not be used to claim full protocol support.

### Request DW1 and address

- `Requester ID[31:16]`, `Tag[15:8]`.
- `First BE[3:0]` must be `4'hF`.
- `Last BE[7:4]` must be `4'h0` for a single-DW request and `4'hF` for a multi-DW request. Partial memory byte enables remain unsupported.
- DW2 is an aligned 32-bit address; bits `[1:0]` must be zero.
- MWr payload starts at DW3 and contains exactly `Length` DWORDs.
- MRd contains exactly three DWORDs and no payload.

## 4. Type 0 configuration requests

### Routing and header fields

- CfgRd0 uses `Fmt=000`, `Type=00100`, `Length=1` and three header DWORDs.
- CfgWr0 uses `Fmt=010`, `Type=00100`, `Length=1`, three header DWORDs and one data DWORD.
- Configuration DW1 contains Requester ID, Tag, `Last BE=0` and First BE.
- Configuration DW2 uses Bus `[31:24]`, Device `[23:19]`, Function `[18:16]`, Extended Register Number `[11:8]`, Register Number `[7:2]` and reserved bits `[1:0]`.
- Only the parameterized single BDF is claimed. A different BDF or nonzero Extended Register Number is dropped with local error code 4.
- CfgRd0 requires a nonzero First BE. CfgWr0 applies First BE to implemented writable fields; a zero First BE is a posted no-op.
- Reserved DW2 bits `[15:12]` are ignored; bits `[1:0]` must be zero.

### Implemented legacy Type 0 registers

Register numbers below are DWORD indices; multiply by four for byte offsets.

| Register | Byte offset | Read value / write behavior |
|---:|---:|---|
| 0 | `00h` | Device ID and Vendor ID; read-only |
| 1 | `04h` | Status is zero; Command implements Memory Space Enable bit 1 and Bus Master Enable bit 2 |
| 2 | `08h` | Parameterized Class Code and Revision ID; read-only |
| 3 | `0Ch` | BIST, Header Type, Latency Timer and Cache Line Size are zero; read-only |
| 4 | `10h` | BAR0; implemented writable base bits `[31:8]` |
| Others | — | Unimplemented reads return zero; writes are ignored |

The default IDs are illustrative educational values, not allocated vendor identifiers. Parameters must be reviewed before using the design in any real system.

### Command register

- Memory Space Enable (Command bit 1) resets to zero and gates both Memory Reads and Memory Writes.
- Bus Master Enable (Command bit 2) resets to zero and is stored/read back, but has no further effect because this endpoint never initiates requests.
- Other Command and Status bits read as zero and ignore writes.
- Only Command byte 0 contains implemented writable bits.

### BAR0 sizing and programming

- BAR0 describes a 32-bit, non-prefetchable, naturally aligned 256-byte memory window.
- Bits `[7:0]` are hardwired zero; only bits `[31:8]` are writable.
- Writing all ones and reading BAR0 returns `0xFFFF_FF00`, from which enumeration software infers 256 bytes.
- Programming a base updates bits `[31:8]`; the test uses `0x1000_0000`.
- BAR0 base and Memory Space Enable reset to zero, so software must reprogram them after reset.
- A memory request hits only when both its first and last byte addresses match the programmed BAR. This rejects requests that begin inside BAR0 and cross its end.

## 5. Target memory

- The internal target is 64 DWORDs/256 bytes.
- Validated posted writes commit one DWORD per cycle.
- Memory is initialized by writes rather than reset; unwritten read data is unknown.
- The target remains unchanged for rejected requests, including writes received while Memory Space Enable is clear.

## 6. Successful CplD responses

For a Memory Read:

- DW0: `Fmt=010`, `Type=01010`, `Length=request length`.
- DW1: endpoint Completer ID, `Status=000`, `Byte Count=4*Length`.
- DW2: original Requester ID and Tag, aligned memory Lower Address.
- DW3 onward: target-memory read data.

For a Configuration Read:

- The same successful CplD format is used with `Length=1`, `Byte Count=4` and `Lower Address=0`.
- DW3 contains the selected configuration DWORD; the requester applies its byte enables.

Configuration Writes and Memory Writes are posted and do not produce completions.

## 7. Error model

| Code | Meaning | Current response |
|---:|---|---|
| 1 | Framing error | Report and restart/drop as appropriate |
| 2 | RX buffer overflow | Report and drain through EOP |
| 3 | Malformed length/address/packet size | Report and drop |
| 4 | Unsupported TLP, BDF or extended register | Report and drop |
| 5 | BAR miss | Report and drop |
| 6 | Memory Space disabled | Report and drop |
| 7 | Unsupported byte enables | Report and drop |

`error_valid` is a one-cycle local debug pulse. It is not a replacement for PCIe error reporting, AER, or correct UR/CRS completion behavior. In particular, rejected non-posted reads currently do not return UR/CRS completions.

## 8. Completion credit model

- CplH and CplD cumulative credit limits initialize to `CPLH_INIT` and `CPLD_INIT`.
- Every CplD requires one CplH credit and `ceil(Length/4)` CplD credits; one data credit represents four DWORDs/16 bytes.
- Credits are consumed when the first TX beat is accepted, reserving sufficient credits for the complete completion.
- `fc_update_valid` supplies new **cumulative** CplH/CplD credit limits, abstracting fields carried by an UpdateFC DLLP. It does not supply incremental credits.
- Independent limit and consumption counters preserve simultaneous updates and consumption. Available credits are the modular subtraction of consumed credits from the current limit.
- In the integrated top, selected UpdateFC-Cpl sideband messages drive these inputs. Physical DLLP encoding and Posted/Non-Posted credit classes remain outside the model.

## 9. Reset

Active-low asynchronous reset clears protocol state, packet counters, completion metadata, local credits, Command bits and BAR0. It does not initialize target memory. RX ready and TX valid are deasserted while reset is active. After reset, configuration must be repeated before memory traffic.

## 10. Intentional non-goals

The Transaction Layer does not implement 64-bit addressing, I/O/atomic/message TLPs, Type 1 configuration requests, PCIe capability structures, completion timeout, multiple outstanding requests, ordering/QoS, TC/VC mapping, ECRC, power management, MSI/MSI-X, AER, or compliance testing. The Data Link and PCS limitations are listed separately below.

Every extension must begin with a written rule reference and corresponding tests; do not infer complete protocol behavior from this simplified model.

## 11. Public format references

- AMD PG213, *Configuration Space*, legacy Type 0 register layout: https://docs.amd.com/r/en-US/pg213-pcie4-ultrascale-plus/Configuration-Space
- AMD PG346, *Requester Request Descriptor Formats*, request-field descriptions: https://docs.amd.com/r/en-US/pg346-cpm-pcie/Requester-Request-Descriptor-Formats

These public implementation documents supplement, rather than replace, the governing PCI and PCI Express specifications.

## 12. Educational Data Link

### Interfaces and framing

- `pcie_data_link` connects 32-bit Transaction Layer streams to 16-bit link streams with `valid/ready/sop/eop` handshakes.
- A link frame contains `{4'b0, Seq[11:0]}`, each TLP DWORD as high then low halfword, and the complemented 32-bit LCRC as high then low halfword.
- A three-DWORD TLP therefore occupies nine link halfwords. The default maximum is 32 TLP DWORDs/67 link halfwords.
- A new TL packet is accepted only with SOP. Once capture starts, the current packet can finish even if the retry buffer has become full.
- Link RX and TL RX use complete-frame buffering; packets are not interleaved. A stalled output holds data and framing stable.

### LCRC and receive sequence checks

- The educational LCRC uses polynomial `0x04C11DB7`, initial value `0xFFFF_FFFF`, and complementation of the final calculated value.
- The calculation covers the 16-bit sequence field and all TLP halfwords, excluding the received LCRC itself.
- Bad LCRC, malformed length/parity and oversized frames are discarded and NAKed. `lcrc_error_count` counts this grouped bad-frame path, not only a distinct physical error type.
- `next_rx_seq` identifies the next expected 12-bit sequence. An exact match is forwarded once and ACKed.
- A sequence behind the expected value in modular 4096 space is a duplicate: it is ACKed again using the last good sequence but is not forwarded again.
- A sequence ahead of expectation is discarded and NAKed without advancing `next_rx_seq`.

### ACK, NAK and retry

- `next_tx_seq` starts at zero after reset or `dl_up` deassertion. It increments only after a complete TL packet is captured.
- Every retry entry stores the complete transmitted link frame, including sequence and LCRC, so replay does not recalculate either field.
- The default retry depth is four. `retry_occupancy` counts captured but unacknowledged packets, and a new packet is backpressured when all entries are occupied.
- ACK sequence numbers are cumulative. An ACK advances the acknowledgment pointer and releases every entry through the acknowledged sequence.
- NAK sequence numbers identify the last good packet. Replay starts at the following sequence and includes all remaining unacknowledged entries.
- There is no replay timer. Loss is detected only when a later valid frame exposes a sequence gap, a bad frame is received, or the environment injects NAK.
- To keep this small model atomic, ACK/NAK are accepted outside TL capture and either between link packets or before a pending link packet's first beat. NAK cancels that zero-beat start and reloads the replay pointer. This is an intentional interface-scheduling simplification.

### Selected flow-control exchange

- `dl_up` enables the Data Link. After reset or link-down, the FC state returns to InitFC1 and sequence/retry state clears.
- InitFC1-Cpl and InitFC2-Cpl sideband exchanges lead to `link_active`. The FC request retries periodically while initialization is incomplete.
- UpdateFC-Cpl produces a one-cycle `fc_update_valid` with cumulative CplH/CplD limits for the Transaction Layer.
- `local_update_valid` queues an UpdateFC-Cpl with the supplied local cumulative limits.
- DLLP types are encoded on the abstract sideband as ACK=0, NAK=1, InitFC1=2, InitFC2=3 and UpdateFC=4.

### Data Link non-goals

The sideband is assumed to contain already validated DLLPs. The design does not implement DLLP CRC-16, physical DLLP symbols/framing, ACK latency/replay timers, Posted or Non-Posted flow-control classes, infinite-credit encodings, link power states, FC arbitration rules, or a complete standards-compliant ACK/NAK scheduler. The behavioral interface is for architecture education and verification practice, not interoperability with a PCIe PHY or root complex.

## 13. Educational Gen1 x1 PCS

### Code-group interface and 8b/10b

- `pcie_ep_pcs_top` exposes `phy_tx_valid/phy_tx_code` and `phy_rx_valid/phy_rx_code`. One valid 10-bit code group is transferred per clock; no serial clock or analog behavior is modeled.
- The codec supports all 256 data symbols and control symbols K28.0 through K28.7, K23.7, K27.7, K29.7 and K30.7. An unsupported K request is flagged and does not update encoder running disparity.
- Code bit 0 is transmission bit `a`, bit 5 is `i`, and bit 9 is `j`. Six-bit and four-bit subcodes use the current RD, including the alternate D.x.A7 cases required to limit run length.
- Reset establishes negative RD. Valid non-neutral code groups toggle RD; neutral groups retain it. The decoder reports an unknown code through `code_error_count` and a legal code used with the wrong starting RD through `disparity_error_count`. Decoder RD does not change for an invalid code.

### COM alignment and ordered sets

- At the Phase 3 code-group interface, the input abstraction is already symbol-synchronous. `rx_aligned` is therefore symbol lock acquired from a valid COM (K28.5), not evidence of serial CDR. Phase 4 separately establishes serial bit alignment before presenting code groups to this interface.
- Before alignment, packet/training parsing is disabled while valid codes continue to train decoder RD. A code or disparity error clears alignment. Another valid COM is required to reacquire it.
- TS1 and TS2 contain 16 symbols: COM, link number, lane number, N_FTS, rate identifier, training control, and ten copies of D10.2 or D5.2 respectively. This implementation transmits link 0, lane 0, N_FTS 3, Gen1 rate identifier `01h`, and zero training control.
- The receiver restarts a training candidate at every COM, checks the rate bit and repeated identifiers, and only then produces a TS1/TS2 event.

### Abstract LTSSM

| State | Transmitter | Forward transition |
|---|---|---|
| Detect | Idle data | Unconditionally advances to Polling when enabled |
| Polling | TS1 | Four complete received TS1 ordered sets |
| Configuration | TS2 | Four complete received TS2 ordered sets |
| L0 | Idle data or STP/END-framed Data Link frames | Error, explicit retrain or received TS1 enters Recovery |
| Recovery | TS1 | Four complete received TS1 ordered sets return to L0 |

`link_up` is asserted only in L0 and drives the Phase 2 `dl_up`. This state machine omits specification timers, lane/link negotiation, Loopback, Hot Reset, Disabled, power states, and many transition rules. It tests architectural sequencing only.

### STP/END transport

- In L0, an accepted Data Link transmit halfword launches STP (K27.7), followed by the unchanged Phase 2 frame. Each 16-bit halfword is sent low byte then high byte. END (K29.7) follows the final halfword.
- The Data Link frame therefore remains `{4'b0, Seq[11:0]}`, TLP high/low halfwords and LCRC high/low halfwords. PCS does not recalculate or modify sequence/LCRC fields.
- No idle symbols are inserted between STP and END. The next non-final halfword is accepted while the current high byte is emitted. A missing halfword terminates the educational frame and increments `tx_underflow_count`.
- Outside frames, D0.0 idle data is transmitted. SKP ordered sets and clock-tolerance compensation are not implemented.
- On receive, STP starts packet collection. Data bytes form halfwords; the most recent halfword is retained until another halfword or END determines its EOP value. STP-derived SOP, EOP and data enter an 80-entry FIFO.
- The FIFO holds one complete maximum 67-halfword Phase 2 frame. Data Link backpressure holds its head stable. If a push is required while full, the remainder of that PCS packet is dropped and `rx_overflow_count` increments; the bounded interface does not apply backpressure into 8b/10b.
- COM or an unexpected control symbol inside a packet aborts collection. Malformed boundaries increment `framing_error_count`. Link-down, retrain and code errors clear partial packet/FIFO state.

### PCS non-goals

The PCS itself remains a code-group-level design. It does not implement elasticity/SKP handling, scrambling used by later PCIe generations, 128b/130b coding, electrical idle, receiver detection, multi-lane deskew, physical DLLP framing, EDB/EDS framing, or interoperability/compliance claims. The validated ACK/NAK/InitFC/UpdateFC sideband remains separate from the serial interface. Serial alignment is confined to the Phase 4 behavioral PMA below.

## 14. Behavioral serial PMA and channel

### Clock and serialization contract

- `pcie_pma_behavioral` accepts one `tx_code_valid/tx_code` request on each `tx_clk` rising edge. In the integrated endpoint, `tx_clk` is the PCS symbol clock `clk`.
- A toggle transfers each request into the bit-clock process. No shift register is driven directly by both clocks.
- The serializer loads on a `bit_clk` falling edge and emits `tx_code[0]` first, followed by bits 1 through 9. `tx_serial` is zero when no code group is active.
- The verification clock plan uses a 100 ns symbol period and 10 ns bit period: exactly ten bit periods per code group. This model does not arbitrate arbitrary clock ratios or resolve metastability and is not a general-purpose CDC block.

### Sliding COM acquisition

- The receiver samples `rx_serial` on `bit_clk` rising edges. While unlocked, it evaluates a new ten-bit candidate at every bit position, not only at preselected symbol boundaries.
- Both legal COM encodings, `10'h17c` and `10'h283`, acquire lock. The initial registered-channel offset is therefore arbitrary within the serial bit stream.
- A detected COM is presented as `rx_code/rx_code_valid`; subsequent complete code groups are presented at ten-bit intervals. Each code remains available for the full symbol period used by the PCS.
- `rx_bit_offset` reports the modulo-ten search phase while unlocked and returns to zero at lock. `rx_lock_count` accumulates successful initial and subsequent acquisitions.
- `realign` clears lock, code-valid and bit-count state. Repeated TS1 COM symbols provide the expected reacquisition stimulus.

### Channel and fault injection

- `pcie_serial_channel_behavioral` models one direction with one bit of registered latency. Two instances form the full-duplex link in the serial integrated testbench.
- `inject_bit_error` XORs the current transmitted sample. `inject_bit_slip` holds the previous channel output for one bit period, repeating a sample and inserting one bit into the subsequent stream.
- Separate 32-bit counters record accepted error and slip injection cycles. Directed pulses last one bit-clock interval and therefore increment each selected counter once.

### Error feedback and recovery

- `pcie_ep_pma_top` requests PMA realignment for an explicit `pma_realign`, `pcs_retrain`, or a symbol-clock-observed change in `code_error_count` or `disparity_error_count`.
- A PCS code/disparity error also drops PCS alignment and moves L0 to the abstract Recovery state. `dl_up` consequently resets Data Link sequence, retry and flow-control state; Transaction Layer BAR0 and Command state remain programmed.
- The bit-error serial test proves this automatic PCS-error-to-PMA-realignment path and completes fresh InitFC/UpdateFC and read traffic afterward.
- A bit slip is not guaranteed to create an 8b/10b code or disparity error. In particular, the directed idle-stream slip leaves the existing PCS error/framing counters unchanged. The slip recovery test therefore applies explicit realign/retrain after verifying injection, then proves relock, retraining and post-recovery CplD traffic. Universal autonomous slip detection is not claimed.

### PMA/channel non-goals

These are behavioral simulation models, not an analog CDR, equalizer, jitter model, hardware transceiver, or electrical interface. They do not establish serial electrical behavior, clock tolerance, analog timing, interoperability, constrained timing closure, or PCI-SIG compliance. Physical DLLPs remain on the validated sideband. Generic synthesis of the model is only a structural/logic-mapping check and must not be interpreted as a realizable SerDes implementation.
