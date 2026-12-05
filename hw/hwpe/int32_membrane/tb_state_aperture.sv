// Directed test for the 32-bit voltage state aperture in hwpe_int32.sv.
//
// The test writes distinct values to low and high lanes, reads neighbouring
// and unwritten lanes back, checks an address beyond V2, and verifies that a
// write is ignored while the engine is busy. A write decoder that aliases
// lanes or a read decoder that ignores the lane index cannot pass.
`timescale 1ns/1ps
module tb_state_aperture;
  logic clk = 0;
  always #5 clk = ~clk;
  logic rst_n = 0;

  logic        periph_req = 0;
  logic        periph_wen = 1;
  logic [3:0]  periph_be = 4'hF;
  logic [31:0] periph_add = 0;
  logic [31:0] periph_wdata = 0;
  wire         periph_gnt;
  wire [31:0]  periph_rdata;
  wire         periph_valid;
  wire         evt;

  snn_hwpe dut (
    .clk_i(clk), .rst_ni(rst_n), .evt_o(evt),
    .tcdm_req_o(), .tcdm_gnt_i(4'd0), .tcdm_add_o(), .tcdm_wen_o(),
    .tcdm_be_o(), .tcdm_wdata_o(), .tcdm_r_valid_i(4'd0), .tcdm_r_data_i(128'd0),
    .periph_req_i(periph_req), .periph_gnt_o(periph_gnt),
    .periph_add_i(periph_add), .periph_wen_i(periph_wen),
    .periph_be_i(periph_be), .periph_wdata_i(periph_wdata),
    .periph_r_data_o(periph_rdata), .periph_r_valid_o(periph_valid)
  );

  task automatic write_reg(input logic [31:0] addr, input logic [31:0] data);
    periph_req = 1; periph_wen = 0; periph_add = addr; periph_wdata = data;
    @(negedge clk);
    periph_req = 0;
    repeat (2) @(negedge clk);
  endtask

  task automatic read_reg(input logic [31:0] addr, input logic [31:0] expected);
    bit valid = 1'b0;
    periph_req = 1; periph_wen = 1; periph_add = addr;
    @(negedge clk);
    for (int t = 0; t < 8; t++) begin
      if (periph_valid) begin
        valid = 1'b1;
        break;
      end
      @(negedge clk);
    end
    if (!valid) begin
      $display("FAIL: addr=%h read valid timeout", addr);
      $fatal(1);
    end
    if (periph_rdata !== expected) begin
      $display("FAIL: addr=%h got=%h expected=%h", addr, periph_rdata, expected);
      $fatal(1);
    end
    periph_req = 0;
    repeat (1) @(negedge clk);
  endtask

  task automatic wait_idle(input string label);
    bit seen = 1'b0;
    int done_count = 0;
    for (int t = 0; t < 200; t++) begin
      @(negedge clk);
      if (evt) done_count++;
      if (done_count > 0 && dut.state == 3'd0) begin
        seen = 1'b1;
        break;
      end
    end
    if (!seen || done_count != 1) begin
      $display("FAIL %s: state=%0d done_count=%0d", label, dut.state, done_count);
      $fatal(1);
    end
  endtask

  initial begin
    repeat (5) @(negedge clk);
    rst_n = 1;
    repeat (2) @(negedge clk);

    // Unwritten lanes read as zero, including V2[11] and an address beyond V2.
    read_reg(32'h0100, 32'h00000000);   // V1[0]
    read_reg(32'h01FC, 32'h00000000);   // V1[63]
    read_reg(32'h0200, 32'h00000000);   // V2[0]
    read_reg(32'h022C, 32'h00000000);   // V2[11]
    read_reg(32'h0230, 32'h00000000);   // beyond V2

    // Distinct values in the first and last hidden lane, and in V2[11].
    write_reg(32'h0100, 32'h11111111);  // V1[0]
    write_reg(32'h01FC, 32'h22222222);  // V1[63]
    write_reg(32'h022C, 32'h33333333);  // V2[11]
    read_reg(32'h0100, 32'h11111111);
    read_reg(32'h01FC, 32'h22222222);
    read_reg(32'h022C, 32'h33333333);
    // A neighbouring lane that was never written must stay zero.
    read_reg(32'h0104, 32'h00000000);   // V1[1]
    read_reg(32'h01F8, 32'h00000000);   // V1[62]

    // A second output lane, then V2[11] and the lane beyond V2 are unchanged.
    write_reg(32'h0200, 32'h44444444);
    read_reg(32'h0200, 32'h44444444);
    read_reg(32'h022C, 32'h33333333);
    read_reg(32'h0230, 32'h00000000);

    // A write while the engine is busy must be ignored. V1[0] holds 256 and the
    // threshold is at its maximum, so the step neither fires nor changes V1[0].
    write_reg(32'h0014, {16'd32768, 16'd0});   // beta 1.0, no input spikes
    write_reg(32'h0018, {16'd32767, 16'd32767});
    write_reg(32'h0000, 32'd2);                 // clear V1, V2, masks and counts
    write_reg(32'h0100, 32'd256);
    write_reg(32'h0000, 32'd1);
    for (int t = 0; t < 20 && dut.state == 3'd0; t++) @(negedge clk);
    if (dut.state == 3'd0) begin
      $display("FAIL busy-write: engine never left IDLE");
      $fatal(1);
    end
    // Raw APB write while the engine is running.
    periph_req = 1; periph_wen = 0; periph_add = 32'h0100;
    periph_wdata = 32'hDEADBEEF;
    @(negedge clk);
    periph_req = 0;
    wait_idle("busy-write");
    read_reg(32'h0100, 32'd256);

    $display("INT32 STATE APERTURE PASS");
    $finish;
  end
endmodule
