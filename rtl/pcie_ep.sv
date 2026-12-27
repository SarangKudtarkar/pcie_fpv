`ifndef BUG
  `define BUG 0
`endif
// Minimal PCIe endpoint: TRANSACTION LAYER ONLY. One whole TLP per beat,
// hdr = {DW0, DW1, DW2}, data = one payload DW.  `BUG 1..5 injects a defect.
module pcie_ep (
  input  logic        clk, rst_n,
  input  logic        rx_valid,
  output logic        rx_ready,
  input  logic [95:0] rx_hdr,
  input  logic [31:0] rx_data,
  output logic        tx_valid,
  input  logic        tx_ready,
  output logic [95:0] tx_hdr,
  output logic [31:0] tx_data,
  output logic        reg_req, reg_wr,
  output logic [7:0]  reg_addr,
  output logic [31:0] reg_wdata,
  input  logic [31:0] reg_rdata,
  input  logic        irq
);
  localparam logic [7:0] MRD = 8'h00, MWR = 8'h40, CFGRD = 8'h04, CFGWR = 8'h44,
                         CPL = 8'h0A, CPLD = 8'h4A;
  localparam logic [2:0]  SC = 3'b000, UR = 3'b001;
  localparam logic [15:0] MY_ID = 16'h0100;

  wire [7:0]  kind     = rx_hdr[95:88];
  wire [9:0]  len      = rx_hdr[73:64];
  wire [15:0] req_id   = rx_hdr[63:48];
  wire [7:0]  tag      = rx_hdr[47:40];
  wire [3:0]  first_be = rx_hdr[35:32];
  wire [31:0] addr     = {rx_hdr[31:2], 2'b00};
  wire [9:0]  cfg_reg  = rx_hdr[11:2];
  wire        posted   = (kind == MWR);

  logic        mem_en, bus_master, msi_en;
  logic [31:0] bar0, msi_addr, msi_data;
  logic [31:0] cfg_rdata;
  always_comb begin
    case (cfg_reg)
      10'h00: cfg_rdata = {16'hABCD, 16'h1234};
      10'h01: cfg_rdata = {16'h0010, 13'b0, bus_master, mem_en, 1'b0};
      10'h04: cfg_rdata = bar0;
      10'h0D: cfg_rdata = 32'h40;
      10'h10: cfg_rdata = {15'b0, msi_en, 16'h0005};
      10'h11: cfg_rdata = msi_addr;
      10'h12: cfg_rdata = msi_data;
      default: cfg_rdata = 32'h0;
    endcase
  end

  wire accept  = rx_valid && rx_ready;
  wire bar_hit = (mem_en || `BUG == 4) && addr[31:12] == bar0[31:12] && addr[11:8] == 0;  // BUG 4
  wire mem_ok  = bar_hit && len == 1;
  wire np      = accept && !posted;

  assign reg_req   = accept && mem_ok &&
                     (kind == MRD || (kind == MWR && (first_be[0] || `BUG == 5)));        // BUG 5
  assign reg_wr    = reg_req && kind == MWR;
  assign reg_addr  = addr[7:0];
  assign reg_wdata = rx_data;

  logic irq_d, msi_q;
  wire  msi_pend = msi_q || (irq && !irq_d && msi_en && bus_master);

  assign rx_ready = (`BUG == 2) ? (!tx_valid && !msi_pend)                    // BUG 2: writes blocked
                  : (`BUG == 3) ? (posted || !tx_valid)                       // BUG 3: passes the MSI
                  : (posted || (!tx_valid && !msi_pend));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mem_en <= 0; bus_master <= 0; msi_en <= 0; bar0 <= 0; msi_addr <= 0; msi_data <= 0;
      tx_valid <= 0; tx_hdr <= '0; tx_data <= 0; irq_d <= 0; msi_q <= 0;
    end else begin
      irq_d <= irq;
      msi_q <= msi_pend;
      if (tx_valid && tx_ready) tx_valid <= 0;

      if (!tx_valid && msi_pend && !np) begin
        tx_valid <= 1; msi_q <= 0;
        tx_hdr   <= {MWR, 14'b0, 10'd1, MY_ID, 8'h00, 8'h0F, msi_addr[31:2], 2'b00};
        tx_data  <= msi_data;
      end else if (np) begin
        logic       ok, rd;
        logic [6:0] low;
        ok  = (kind == MRD) ? mem_ok : (kind == CFGRD || kind == CFGWR);
        rd  = ok && (kind == MRD || kind == CFGRD);
        low = (kind == MRD) ? addr[6:0] : 7'd0;
        tx_valid <= 1;
        tx_hdr   <= {rd ? CPLD : CPL, 14'b0, rd ? 10'd1 : 10'd0,
                     MY_ID, ok ? SC : UR, 1'b0, 12'd4,
                     req_id, (`BUG == 1) ? 8'h00 : tag, 1'b0, low};               // BUG 1
        tx_data  <= !rd ? 32'h0 : (kind == MRD) ? reg_rdata : cfg_rdata;
      end

      if (accept && kind == CFGWR) begin
        case (cfg_reg)
          10'h01: if (first_be[0]) begin mem_en <= rx_data[1]; bus_master <= rx_data[2]; end
          10'h04: bar0 <= {rx_data[31:12], 12'b0};
          10'h10: if (first_be[2]) msi_en <= rx_data[16];
          10'h11: msi_addr <= {rx_data[31:2], 2'b00};
          10'h12: msi_data <= {16'h0, rx_data[15:0]};
          default: ;
        endcase
      end
    end
  end
endmodule
