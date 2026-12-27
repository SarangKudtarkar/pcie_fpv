// Black-box checker: its own model of the endpoint, built from the ports only.
module pcie_props (
  input logic clk, rst_n, rx_valid, rx_ready,
  input logic [95:0] rx_hdr,
  input logic [31:0] rx_data,
  input logic tx_valid, tx_ready,
  input logic [95:0] tx_hdr,
  input logic [31:0] tx_data,
  input logic reg_req, reg_wr,
  input logic [7:0]  reg_addr,
  input logic [31:0] reg_wdata, reg_rdata,
  input logic irq
);
  wire [7:0]  kind   = rx_hdr[95:88];
  wire        posted = kind == 8'h40;
  wire        mrd    = kind == 8'h00, cfgrd = kind == 8'h04, cfgwr = kind == 8'h44;
  wire [31:0] addr   = {rx_hdr[31:2], 2'b00};
  wire [9:0]  creg   = rx_hdr[11:2];
  wire        acc    = rx_valid && rx_ready;
  wire        np_acc = acc && !posted;

  // ---------------- reference configuration space ----------------
  logic        m_mem, m_bm, m_msi;
  logic [31:0] m_bar, m_maddr, m_mdata;
  wire [31:0] m_cfg = creg == 10'h00 ? 32'hABCD1234
                    : creg == 10'h01 ? {16'h0010, 13'b0, m_bm, m_mem, 1'b0}
                    : creg == 10'h04 ? m_bar
                    : creg == 10'h0D ? 32'h40
                    : creg == 10'h10 ? {15'b0, m_msi, 16'h0005}
                    : creg == 10'h11 ? m_maddr
                    : creg == 10'h12 ? m_mdata : 32'h0;
  wire hit    = m_mem && addr[31:12] == m_bar[31:12] && addr[11:8] == 0;
  wire mem_ok = hit && rx_hdr[73:64] == 10'd1;
  wire ok     = mrd ? mem_ok : (cfgrd || cfgwr);
  wire rd     = ok && (mrd || cfgrd);

  // ---------------- what must come out ----------------
  wire is_cpl = tx_hdr[95:88] == 8'h0A || tx_hdr[95:88] == 8'h4A;
  wire is_msi = tx_hdr[95:88] == 8'h40;
  logic        was_valid, was_ready, np_q, rd_q, ok_q, irq_q, owed_q;
  logic [23:0] idtag_q;
  logic [31:0] data_q, maddr_q, mdata_q;
  wire new_tx  = tx_valid && (!was_valid || was_ready);
  wire irq_ev  = irq && !irq_q && m_msi && m_bm;
  wire msi_out = new_tx && is_msi;
  wire owed    = (owed_q && !msi_out) || irq_ev;      // interrupt seen, MSI not sent yet

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      m_mem <= 0; m_bm <= 0; m_msi <= 0; m_bar <= 0; m_maddr <= 0; m_mdata <= 0;
      was_valid <= 0; was_ready <= 0; np_q <= 0; irq_q <= 0; owed_q <= 0;
      rd_q <= 0; ok_q <= 0; idtag_q <= 0; data_q <= 0; maddr_q <= 0; mdata_q <= 0;
    end else begin
      was_valid <= tx_valid; was_ready <= tx_ready;
      irq_q <= irq; owed_q <= owed;
      np_q <= np_acc; rd_q <= rd; ok_q <= ok; idtag_q <= rx_hdr[63:40];
      data_q <= !rd ? 32'h0 : mrd ? reg_rdata : m_cfg;
      maddr_q <= m_maddr; mdata_q <= m_mdata;
      if (acc && cfgwr) case (creg)
        10'h01: if (rx_hdr[32]) begin m_mem <= rx_data[1]; m_bm <= rx_data[2]; end
        10'h04: m_bar <= {rx_data[31:12], 12'b0};
        10'h10: if (rx_hdr[34]) m_msi <= rx_data[16];
        10'h11: m_maddr <= {rx_data[31:2], 2'b00};
        10'h12: m_mdata <= {16'h0, rx_data[15:0]};
        default: ;
      endcase
    end
  end

  default clocking cb @(posedge clk); endclocking

  // handshake
  ast_tx_stable:   assert property (disable iff (!rst_n) tx_valid && !tx_ready |=>
                     tx_valid && $stable(tx_hdr) && $stable(tx_data));
  // completions: exactly one, with the right fields
  ast_cpl_next:    assert property (disable iff (!rst_n) np_acc |=> new_tx && is_cpl);
  ast_cpl_only:    assert property (disable iff (!rst_n) new_tx && is_cpl |-> np_q);
  ast_cpl_id:      assert property (disable iff (!rst_n) new_tx && is_cpl |-> tx_hdr[31:8] == idtag_q);
  ast_cpl_status:  assert property (disable iff (!rst_n) new_tx && is_cpl |-> tx_hdr[47:45] == (ok_q ? 3'b000 : 3'b001));
  ast_cpl_fmt:     assert property (disable iff (!rst_n) new_tx && is_cpl |->
                     tx_hdr[95:88] == (rd_q ? 8'h4A : 8'h0A) && tx_hdr[73:64] == (rd_q ? 10'd1 : 10'd0));
  ast_cpl_data:    assert property (disable iff (!rst_n) new_tx && is_cpl && rd_q |-> tx_data == data_q);
  // register bus behind BAR0
  ast_reg_on_hit:  assert property (disable iff (!rst_n) reg_req |-> acc && mem_ok && (mrd || posted));
  ast_reg_dir:     assert property (disable iff (!rst_n) reg_req |-> reg_wr == posted && reg_addr == addr[7:0]);
  ast_reg_wdata:   assert property (disable iff (!rst_n) reg_wr |-> reg_wdata == rx_data);
  ast_wr_done:     assert property (disable iff (!rst_n) acc && posted && mem_ok && rx_hdr[32] |-> reg_wr);
  ast_no_be_no_wr: assert property (disable iff (!rst_n) acc && posted && !rx_hdr[32] |-> !reg_req);
  // ordering
  ast_posted_free: assert property (disable iff (!rst_n) rx_valid && posted |-> rx_ready);
  ast_msi_order:   assert property (disable iff (!rst_n) np_acc |-> !owed);   // a completion never passes an MSI
  // MSI
  ast_tx_kind:     assert property (disable iff (!rst_n) new_tx |-> is_cpl || (is_msi && owed_q));
  ast_msi_payload: assert property (disable iff (!rst_n) msi_out |-> tx_hdr[31:0] == maddr_q && tx_data == mdata_q);

  cov_msi:         cover property (disable iff (!rst_n) msi_out);
  cov_ur:          cover property (disable iff (!rst_n) new_tx && is_cpl && !ok_q);
  cov_bar_read:    cover property (disable iff (!rst_n) np_acc && mrd && mem_ok);
  cov_bar_write:   cover property (disable iff (!rst_n) reg_wr);
  cov_write_passes_cpl: cover property (disable iff (!rst_n) tx_valid && is_cpl && !tx_ready && acc && posted);
  cov_irq_while_busy:   cover property (disable iff (!rst_n) tx_valid && is_cpl && irq_ev);

`ifdef FORMAL
  // ---------------- environment ----------------
  asm_rx_hold: assume property (rx_valid && !rx_ready |=>
                 rx_valid && $stable(rx_hdr) && $stable(rx_data));
  asm_tx_fair: assume property (s_eventually tx_ready);
  // one waiting request is overtaken by at most one new interrupt
  logic overtaken;
  wire  waiting = rx_valid && !rx_ready && !posted;
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) overtaken <= 0;
    else        overtaken <= waiting && (overtaken || irq_ev);
  `ifndef STARVE
  asm_irq_once: assume property (waiting && overtaken |-> !irq_ev);
  `endif
  // ---------------- progress ----------------
  ast_np_served:     assert property (disable iff (!rst_n) rx_valid && !posted |-> s_eventually rx_ready);
  ast_cpl_delivered: assert property (disable iff (!rst_n) np_acc |-> s_eventually (tx_valid && tx_ready && is_cpl));
  ast_msi_delivered: assert property (disable iff (!rst_n) irq_ev |-> s_eventually (tx_valid && tx_ready && is_msi));
`endif
endmodule
