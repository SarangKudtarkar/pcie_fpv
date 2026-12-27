# PCIe endpoint formal verification

JasperGold FPV of a simplified PCIe **transaction-layer** endpoint: configuration space,
one 4 KB BAR, memory reads and writes, completions and MSI. No data link or physical layer.

## Run
    bash pcie_fpv.sh sim 0       # random simulation of the assertions (Verilator)
    bash pcie_fpv.sh formal 0    # JasperGold
    bash pcie_fpv.sh formal 3    # with an injected bug
    bash pcie_fpv.sh regress     # all bugs, pass/fail summary

## Approach
- **Cut-point abstraction:** only the endpoint is verified. The register bus read data and the
  interrupt are free inputs, so any block behind BAR0 is covered.
- **Black-box reference model:** the checker sees ports only and keeps its own config space.

## Assumptions
| Name | Meaning | Risk |
|---|---|---|
| asm_rx_hold | The host holds a request until accepted | Standard handshake rule |
| asm_tx_fair | The host eventually accepts | Needed for progress only |
| asm_irq_once | One waiting request is overtaken by at most one new interrupt | Restricts the interrupt source |

`STARVE=1 bash pcie_fpv.sh formal 0` removes asm_irq_once. The expected counterexample on
ast_np_served shows that MSI has fixed priority: a source that keeps raising interrupts can
block reads. A real fix would be fair arbitration.

## Injected bugs
| BUG | Defect | Expected to fail |
|---|---|---|
| 1 | Completion tag is zero | ast_cpl_id |
| 2 | Stalled completion blocks posted writes | ast_posted_free |
| 3 | Completion passes a pending MSI | ast_msi_order |
| 4 | BAR decodes with memory space disabled | ast_reg_on_hit, ast_cpl_status |
| 5 | Byte enables ignored on writes | ast_no_be_no_wr |

## Limits
One-DW accesses, one TLP per beat, one outstanding completion. No credits, replay, link
training, error messages or split completions. IDs are placeholders.
