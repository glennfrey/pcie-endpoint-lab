# Endpoint Specification

## 1. Scope

The DUT is a single-function, single-VC educational endpoint target operating on 32-bit TLP stream interfaces. It supports selected Type 0 Configuration Read/Write requests, aligned 32-bit-address 3DW Memory Read/Write requests, and successful Completion with Data (CplD) responses.

The design is an educational Transaction Layer subset. It is not a complete PCIe controller and makes no claim of PCI-SIG compliance.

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
- DLLP encoding, flow-control initialization sequencing and link-level exchange remain outside the current model.

## 9. Reset

Active-low asynchronous reset clears protocol state, packet counters, completion metadata, local credits, Command bits and BAR0. It does not initialize target memory. RX ready and TX valid are deasserted while reset is active. After reset, configuration must be repeated before memory traffic.

## 10. Intentional non-goals

The current model does not implement 64-bit addressing, I/O/atomic/message TLPs, Type 1 configuration requests, PCIe capability structures, completion timeout, multiple outstanding requests, ordering/QoS, TC/VC mapping, ECRC, DLLPs, sequence numbers, LCRC, retry, LTSSM, physical coding, power management, MSI/MSI-X, AER, or compliance testing.

Every extension must begin with a written rule reference and corresponding tests; do not infer complete protocol behavior from this simplified model.

## 11. Public format references

- AMD PG213, *Configuration Space*, legacy Type 0 register layout: https://docs.amd.com/r/en-US/pg213-pcie4-ultrascale-plus/Configuration-Space
- AMD PG346, *Requester Request Descriptor Formats*, request-field descriptions: https://docs.amd.com/r/en-US/pg346-cpm-pcie/Requester-Request-Descriptor-Formats

These public implementation documents supplement, rather than replace, the governing PCI and PCI Express specifications.
