# Formal test plan

| Requirement | Properties | Cover |
|---|---|---|
| A stalled packet does not change | ast_tx_stable | - |
| Every non-posted request gets exactly one completion | ast_cpl_next, ast_cpl_only, ast_cpl_delivered | cov_bar_read |
| Completion carries requester ID and tag | ast_cpl_id | - |
| Unsupported requests return UR | ast_cpl_status, ast_cpl_fmt | cov_ur |
| Read data is correct | ast_cpl_data | cov_bar_read |
| Registers are touched only on a legal BAR0 hit | ast_reg_on_hit, ast_reg_dir, ast_reg_wdata, ast_wr_done | cov_bar_write |
| A write with byte enable 0 has no effect | ast_no_be_no_wr | - |
| Posted writes pass a stalled completion | ast_posted_free | cov_write_passes_cpl |
| A completion does not pass an MSI | ast_msi_order | cov_irq_while_busy |
| MSI is sent with the programmed address and data | ast_tx_kind, ast_msi_payload, ast_msi_delivered | cov_msi |
| No request waits forever | ast_np_served | - |

## Sign-off criteria
1. Every assertion proven, or bounded with the depth written down and justified.
2. Every cover reachable.
3. check_cov reviewed; unchecked logic explained.
4. Each injected bug gives a counterexample.
5. Assumptions reviewed (see README).
