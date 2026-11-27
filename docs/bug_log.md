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
