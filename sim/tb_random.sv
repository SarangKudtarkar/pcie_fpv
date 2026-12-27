// Random stimulus that respects the formal environment; the bound checker judges.
module tb_random;
  logic clk = 0;
  always #5 clk = ~clk;
  logic rst_n = 0, rx_valid = 0, tx_ready = 1, irq = 0;
  logic rx_ready, tx_valid, reg_req, reg_wr;
  logic [95:0] rx_hdr = 0, tx_hdr;
  logic [31:0] rx_data = 0, tx_data, reg_wdata, reg_rdata = 0;
  logic [7:0]  reg_addr;
  pcie_ep dut (.*);

  function automatic logic [31:0] pick_base();
    return ($urandom % 4 == 0) ? 32'hE000_0000 : 32'hF000_0000;
  endfunction

  task automatic new_request();
    logic [7:0]  kind;
    logic [31:0] dw2;
    logic [3:0]  be  = ($urandom % 5 == 0) ? 4'h0 : 4'hF;
    logic [9:0]  len = ($urandom % 20 == 0) ? 10'd2 : 10'd1;
    int          r, regs[8] = '{0, 1, 4, 13, 16, 17, 18, 2};
    case ($urandom % 10)
      0, 1, 2: kind = 8'h40;       // MWr
      3, 4, 5: kind = 8'h00;       // MRd
      6, 7:    kind = 8'h44;       // CfgWr
      8:       kind = 8'h04;       // CfgRd
      default: kind = 8'h20;       // unsupported
    endcase
    r = regs[$urandom % 8];
    if (kind == 8'h44 || kind == 8'h04) dw2 = {16'h0100, 4'h0, 10'(r), 2'b00};
    else dw2 = pick_base() + 32'(($urandom % 7) * 4);
    rx_hdr  = {kind, 14'b0, len, 16'($urandom), 8'($urandom), 4'h0, be, dw2};
    case (r)
      1:       rx_data = ($urandom % 4 == 0) ? 32'h0 : 32'h6;
      4:       rx_data = pick_base();
      16:      rx_data = ($urandom % 4 == 0) ? 32'h0 : 32'h0001_0000;
      default: rx_data = $urandom;
    endcase
    if (kind == 8'h40) rx_data = $urandom;
  endtask

  logic taken = 1;
  initial begin
    int cycles = 200000, seed = 1;
    void'($value$plusargs("CYCLES=%d", cycles));
    void'($value$plusargs("SEED=%d", seed));
    void'($urandom(seed));
    repeat (4) @(negedge clk);
    rst_n = 1;
    repeat (cycles) begin
      @(negedge clk);
      if (taken) begin                       // hold a request until it is taken
        rx_valid = $urandom % 4 != 0;
        if (rx_valid) new_request();
      end
      tx_ready  = $urandom % 3 != 0;
      if ($urandom % 6 == 0) irq = ~irq;
      reg_rdata = $urandom;
      @(posedge clk);
      taken = !rx_valid || rx_ready;
    end
    $display("SIM PASS: %0d cycles", cycles);
    $finish;
  end
endmodule
