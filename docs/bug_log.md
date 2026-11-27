# Bug and Improvement Log

## B01 — Parallel posted writes caused excessive synthesis logic

**Symptom:** A small educational endpoint mapped to an estimated 68,722 logic cells in the initial Yosys Xilinx 7-series flow.

**Root cause:** The decode state wrote up to 32 variable-indexed DWORDs into target memory in one cycle, creating multi-write memory and large selection logic.

**Fix:** Validate the complete packet, then commit one DWORD per cycle in `COMMIT_WRITE`.

**Evidence:** All 13 directed tests pass, including the 16-DW write/read test. The same synthesis flow now estimates 1,403 logic cells. See `implementation.md`.

## B02 — Credit interface used incremental updates and incorrect data units

**Symptom:** A completion consumed one data credit per DWORD, and UpdateFC inputs added credits to the available count.

**Root cause:** The initial model treated the flow-control inputs as local credit returns rather than cumulative credit limits and did not use 16-byte data-credit units.

**Fix:** Consume `ceil(Length/4)` data credits, maintain cumulative limit and consumption counters independently, and update limits on `fc_update_valid`.

**Evidence:** Tests 1–3 verify that 4-DW and 1-DW completions each consume one data credit and that cumulative updates release a blocked completion.

## B03 — Single-DW Last BE was not checked

**Symptom:** A single-DW request with nonzero Last BE could pass validation.

**Root cause:** Last BE was checked only for multi-DW requests.

**Fix:** Require Last BE = `4'h0` when Length = 1 and `4'hF` for multi-DW full-DW requests.

**Evidence:** Test 11 injects an invalid single-DW Last BE and checks error code 7. Existing legal single-DW traffic continues to pass.

## B04 — Interfaces remained active during asynchronous reset

**Symptom:** RX ready and TX valid depended only on protocol state, allowing them to remain asserted while reset was active.

**Root cause:** Interface outputs were not explicitly gated by `rst_n`.

**Fix:** Gate RX ready and TX valid with `rst_n`.

**Evidence:** Test 13 resets the DUT during a stalled completion, checks immediate interface deactivation, releases reset, reprograms BAR0/Command through CfgWr0 and completes a legal read.

## B05 — Constant configuration outputs created combinational-order lint warnings

**Symptom:** Verilator reported `ALWCOMBORDER` and `UNOPTFLAT` for the fixed BAR mask and Completer ID after Phase 1 integration.

**Root cause:** Constant outputs were assigned inside the main `always_comb` block after logic that consumed the BAR mask. This created an apparent ordering/circular dependency even though the values were constants.

**Fix:** Move the fixed BAR mask and parameterized Completer ID to independent continuous assignments.

**Evidence:** Verilator 5.006 `--lint-only -Wall` completes without warnings, and all 19 directed tests still pass.

## B06 — Multi-DWORD retry capture reused one storage index

**Symptom:** The first Data Link draft compiled, but its capture index remained at one after the second DWORD, so later payload would overwrite the same retry locations.

**Root cause:** The continuation branch updated CRC and storage but did not increment `cap_dw_index` on non-EOP beats.

**Fix:** Increment the capture DWORD index for every accepted non-EOP continuation; retain the single-DWORD special case and calculate the final frame length from the last index.

**Evidence:** Standalone normal, cumulative-ACK and multi-packet replay tests compare every forwarded DWORD; integrated four-DWORD MWr/MRd readback also passes.

## B07 — RX frame-count cleanup temporarily rejected every valid frame

**Symptom:** A width-cleanup edit treated `rx_count` as the final halfword index and caused repeated NAK/replay of a valid three-DWORD frame even though its LCRC check passed.

**Root cause:** The receiver increments `rx_count` on the EOP transfer, so the check state sees the total frame halfword count. The cleanup had used the wrong parity and minimum-length interpretation.

**Fix:** Document total-count semantics, require an odd total of at least five halfwords, and derive forwarded DWORD length as `floor(rx_count/2)-1`. Preserve a legal EOP in the final storage slot.

**Evidence:** The standalone nine-test regression passes, including normal frames, replay recovery and raw sequence cases; Verilator width/index lint is clean.

## B08 — NAK and a pending next packet could deadlock

**Symptom:** After a future-sequence error, the receiver held NAK and stopped link reception while the sender had activated its next frame at position zero. The sender waited for link ready and the NAK waited for TX to become idle.

**Root cause:** ACK/NAK were initially accepted only with `tx_active=0`, but activating a packet and transferring its first beat are separate states.

**Fix:** Accept ACK/NAK before a pending packet's first beat as well as between packets. On NAK, cancel the zero-beat start, clear TX position, and reload replay from the first unacknowledged entry. Gate normal TX startup during that NAK update.

**Evidence:** The directed two-lost-TLP/future-TLP test now replays all three outstanding frames, delivers each exactly once and drains retry occupancy. Verilator remains warning-free.

## B09 — First PCS integration omitted STP-derived SOP

**Symptom:** The first PCS-integrated configuration frame reached the Data Link with correct halfwords, EOP and LCRC, but `next_rx_seq` remained zero and BAR0 was never programmed.

**Root cause:** The initial PCS-to-Data-Link interface carried EOP but tied Data Link SOP low. The Data Link correctly ignored all halfwords because no packet start was observed. The standalone PCS scoreboard initially checked only data/EOP, so it did not expose the missing metadata.

**Fix:** Derive SOP from STP, retain it with the first delayed halfword, store SOP alongside data/EOP in the PCS FIFO, and connect it to the Data Link. The PCS-integrated monitor now checks outbound SOP as well.

**Evidence:** Enumeration, CfgRd0, four-DWORD MWr/MRd readback, corrupted-MRd NAK/replay and outbound backpressure all pass through two trained PCS instances. The original 32 Phase 0–2 groups and standalone PCS regression also pass.

## B10 — Idle-stream bit slip did not justify automatic recovery

**Symptom:** The first serial integrated slip test expected link-down and PMA relock, but both ends remained in L0 and the next sequence-zero request was rejected as a duplicate. The channel slip counter proved that injection occurred.

**Root cause:** This was an incorrect testbench recovery assumption, not evidence of a failed error-feedback wire. Instrumentation showed no new code, disparity or framing error after the idle-stream insertion. The PMA remains locked until an explicit request or PCS code/disparity error, and an inserted bit is not guaranteed to make every 8b/10b stream invalid. Consequently, the existing error-driven feedback had no event to detect.

**Fix:** Keep automatic PCS-error-driven realignment for the serial bit-error test. After verifying idle-stream slip injection, use the explicit PMA realign and PCS retrain controls, then check relock/retraining and post-recovery traffic. Document that universal autonomous slip detection is not claimed. Also rename the inherited fatal message from “PCS endpoint” to “serial endpoint.”

**Evidence:** The serial bit-error test increments a PCS error counter, automatically relocks/retrains and returns the tag-34 CplD. The explicit slip-recovery test increments the slip and PMA lock counters, restarts Data Link sequence zero and returns the exact tag-35 four-DWORD CplD. All Phase 0–4 directed regressions and lint pass.
