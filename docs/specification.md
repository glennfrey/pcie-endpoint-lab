# Endpoint Specification

## 1. Scope

The DUT is a single-VC educational endpoint target operating on 32-bit TLP stream interfaces. It supports successful aligned 32-bit-address Memory Read and Memory Write transactions. Configuration inputs are static while a request is being processed.

## 2. Stream protocol

Both interfaces use `valid`, `ready`, `sop`, `eop`, and 32-bit `data`.

- A transfer occurs only when `valid && ready` at a rising clock edge.
- `sop` marks the first header DWORD and `eop` marks the last packet DWORD.
- The transmitter must hold `valid`, `data`, `sop`, and `eop` stable during a stalled beat.
- RX backpressure is permitted only between complete requests in the baseline; after accepting SOP, the DUT reserves buffer space through EOP or enters the bounded overflow/drop path.
- Packets cannot be interleaved on either interface.

## 3. Supported TLP fields

### Request DW0

- `Fmt[31:29]`: `000` for MRd, `010` for MWr.
- `Type[28:24]`: `00000` for Memory.
- `Length[9:0]`: 1 through 32 DW.
- Other fields are ignored by the baseline and must not be used to claim full protocol support.

### Request DW1

- `Requester ID[31:16]`, `Tag[15:8]`.
- `Last BE[7:4]`, `First BE[3:0]`: full enables only in the baseline.

### Request DW2

- Aligned 32-bit address; bits `[1:0]` must be zero.
- MWr payload starts at DW3 and contains exactly `Length` DWORDs.

### Successful CplD

- DW0: `Fmt=010`, `Type=01010`, `Length=request length`.
- DW1: configured Completer ID, `Status=000`, `Byte Count=4*Length`.
- DW2: original Requester ID and Tag, aligned Lower Address.
- DW3 onward: target-memory read data.

## 4. Address map and memory

- `cfg_bar0_base` and `cfg_bar0_mask` define the BAR matching rule.
- A request hits only when both its first and last byte addresses match the BAR.
- The baseline internal memory is 64 DWORDs/256 bytes.
- The normal test configuration uses base `0x1000_0000`, mask `0xFFFF_FF00`.
- Internal read data is unknown until written; tests must initialize locations before checking them.

## 5. Error model

| Code | Meaning | Baseline response |
|---:|---|---|
| 1 | Framing error | Report and restart/drop as appropriate |
| 2 | RX buffer overflow | Report and drain through EOP |
| 3 | Malformed length/address/packet size | Report and drop |
| 4 | Unsupported TLP | Report and drop |
| 5 | BAR miss | Report and drop |
| 6 | Memory Space disabled | Report and drop |
| 7 | Unsupported byte enables | Report and drop |

`error_valid` is a one-cycle pulse with a valid `error_code`. This local error interface is not a replacement for PCIe error reporting, AER, or correct UR/CRS completion behavior.

## 6. Completion credit model

- CplH and CplD credits initialize to `CPLH_INIT` and `CPLD_INIT`.
- A CplD requires one CplH credit and `Length` CplD credits.
- Credits are reserved when the first TX beat is accepted.
- `fc_update_valid` adds the supplied credits; simultaneous update and consumption must preserve both operations.
- Credit arithmetic width and overflow/underflow closure are student assignments.

## 7. Reset

Active-low asynchronous reset clears protocol state, packet counters, completion metadata, and local credits. It does not initialize target memory. No request is accepted while reset is active.

## 8. Intentional non-goals

The baseline does not implement 64-bit addressing, configuration/IO/atomic/message TLPs, completion timeout, multiple outstanding requests, ordering/QoS, TC/VC mapping, ECRC, DLLPs, sequence numbers, LCRC, retry, LTSSM, physical coding, power management, MSI/MSI-X, AER, or compliance testing.

Every extension must begin with a written rule reference and corresponding tests; do not infer behavior only from this simplified model.
