# PCIe endpoint formal verification

JasperGold FPV of a simplified PCIe **transaction-layer** endpoint: configuration space,
one 4 KB BAR, memory reads and writes, completions and MSI. There is no data link or
physical layer.

```
Root Complex  <-- TLPs -->  pcie_ep  -->  register bus behind BAR0
                                     <--  interrupt
```

## Run

    bash pcie_fpv.sh gen         # write the repo into ./pcie_fpv
    bash pcie_fpv.sh sim 0       # random simulation of the assertions (Verilator)
    bash pcie_fpv.sh formal 0    # JasperGold
    bash pcie_fpv.sh formal 3    # with injected bug 3
    bash pcie_fpv.sh regress     # all six builds, one summary

To debug a counterexample in the GUI, from inside `pcie_fpv/`:

    sed '/^exit -force/d' formal/fpv.tcl > formal/fpv_gui.tcl
    env BUG=3 jg -proj jgp_gui_bug3 formal/fpv_gui.tcl

## Layout

| Path | Content |
|---|---|
| `rtl/pcie_ep.sv` | Endpoint, with five injectable bugs |
| `formal/pcie_props.sv` | Reference model, assumptions, assertions, covers |
| `formal/fpv.tcl` | JasperGold run and formal coverage |
| `sim/tb_random.sv` | Random stimulus for the same assertions |
| `docs/testplan.md` | Requirement to property mapping |

## Approach

- **Cut-point abstraction:** only the endpoint is verified. Register read data and the
  interrupt are free inputs, so the proof does not depend on the block behind BAR0.
- **Black-box reference model:** the checker sees ports only and keeps its own
  configuration space.
- **Bug injection:** each defect shows that a specific property can fail.

## Assumptions

| Name | Meaning | Risk |
|---|---|---|
| `asm_rx_hold` | The host holds a request until it is accepted | Standard handshake rule |
| `asm_tx_fair` | The host eventually accepts | Needed for progress properties only |
| `asm_irq_once` | One waiting request is overtaken by at most one new interrupt | Restricts the interrupt source |

MSI has fixed priority over completions, so a source that keeps raising interrupts could
block reads. `STARVE=1 bash pcie_fpv.sh formal 0` removes `asm_irq_once`; a counterexample on
`ast_np_served` is expected. A real design would arbitrate fairly.

## Injected bugs

| BUG | Defect | Expected to fail |
|---|---|---|
| 1 | Completion tag is zero | `ast_cpl_id` |
| 2 | Stalled completion blocks posted writes | `ast_posted_free` |
| 3 | Completion passes a pending MSI | `ast_msi_order` |
| 4 | BAR decodes with memory space disabled | `ast_reg_on_hit`, `ast_cpl_status` |
| 5 | Byte enables ignored on writes | `ast_no_be_no_wr` |

## Case study: completion overtakes an interrupt (bug 3)

```systemverilog
rx_ready = posted || !tx_valid;                  // bug: ignores a pending MSI
rx_ready = posted || (!tx_valid && !msi_pend);   // correct
```

JasperGold found a 6-cycle counterexample on `ast_msi_order`:

| Cycle | Event |
|---|---|
| 1, 3 | Non-posted requests (configuration, needed before an MSI can be owed) |
| 5 | The interrupt rises and another non-posted request is accepted in the same cycle |
| 6 | The completion is sent first; the MSI is still waiting |

An MSI is a posted write, and a completion must not pass it. Otherwise software can read
"done" before the interrupt arrives and then receive a stale interrupt. The fix holds
non-posted requests while an MSI is pending, and never blocks posted writes.

## Results (recorded 28 December 2026)

### Simulation (Verilator, 200,000 cycles)

The clean build passes, each of the five bugs is caught and all six covers are hit. The
header checks `ast_cpl_hdr` and `ast_msi_hdr` caught three hand-made header faults.

### JasperGold

| Item | Result |
|---|---|
| Bug 3 | Counterexample on `ast_msi_order`, 6 cycles |
| Clean build proof summary | To be recorded |
| Bugs 1, 2, 4, 5 | To be recorded |
| Progress (liveness) properties | To be recorded |

Formal coverage, design only (checker subtracted), from a run **before** `ast_cpl_hdr` and
`ast_msi_hdr` were added:

| Metric | Covered |
|---|---|
| Stimuli | 550 / 659 (83.5%) |
| Checker | 525 / 659 (79.7%) |
| Formal | 525 / 659 (79.7%) |

Still open: rerun with the new checks, review unreachable and unchecked items, and record
any waivers with reasons.

## Sign-off checklist

- [ ] Every assertion proven, or bounded with the depth written down and justified
- [ ] Every cover reachable
- [ ] Formal coverage reviewed; unchecked and unreachable logic explained
- [ ] Each injected bug gives a counterexample in JasperGold
- [ ] Assumptions reviewed

## Limitations

One-DW accesses, one TLP per beat, one outstanding completion. No credits, replay, link
training, error messages or split completions. Only `MWr` is treated as posted. Device and
vendor IDs are placeholders.
