// Directed test for the 32-bit voltage state aperture in hwpe_int32.sv.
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
    periph_req = 1; periph_wen = 1; periph_add = addr;
    @(negedge clk);
    repeat (2) @(negedge clk);
    if (periph_rdata !== expected) begin
      $display("FAIL: addr=%h got=%h expected=%h", addr, periph_rdata, expected);
      $fatal(1);
    end
    periph_req = 0;
    repeat (1) @(negedge clk);
  endtask

  initial begin
    repeat (5) @(negedge clk);
    rst_n = 1;
    repeat (2) @(negedge clk);

    write_reg(32'h010C, 32'h12345678);
    read_reg(32'h010C, 32'h12345678);
    write_reg(32'h0200, 32'hA5A5A5A5);
    read_reg(32'h0200, 32'hA5A5A5A5);

    $display("INT32 STATE APERTURE PASS");
    $finish;
  end
endmodule
