// Directed tests for Q31 decay, negative voltages, the beta 32768 identity case,
// int32 clamp and threshold reset.
`timescale 1ns/1ps
module tb_datapath;
  localparam logic signed [31:0] INT32_MAX = 32'sd2147483647;

  logic clk = 0;
  always #5 clk = ~clk;
  logic rst_n = 0;

  logic        periph_req = 0;
  logic        periph_wen = 1;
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
    .periph_be_i(4'hF), .periph_wdata_i(periph_wdata),
    .periph_r_data_o(periph_rdata), .periph_r_valid_o(periph_valid)
  );

  task automatic write_reg(input logic [31:0] addr, input logic [31:0] data);
    periph_req = 1; periph_wen = 0; periph_add = addr; periph_wdata = data;
    @(negedge clk);
    periph_req = 0;
    repeat (2) @(negedge clk);
  endtask

  task automatic do_reset;
    rst_n = 0;
    periph_req = 0;
    repeat (3) @(negedge clk);
    rst_n = 1;
    repeat (2) @(negedge clk);
  endtask

  task automatic run_step;
    write_reg(32'h0000, 32'd1);
    for (int t = 0; t < 12; t++) begin
      @(posedge clk);
      $display("t=%0d state=%0d cnt=%0d V1=%0d V2=%0d", t, dut.state,
               dut.decay_cnt_q, dut.V1_q[0], dut.V2_q[0]);
    end
    write_reg(32'h0000, 32'd0);
    repeat (60) @(posedge clk);
  endtask

  initial begin
    repeat (5) @(negedge clk);
    rst_n = 1;
    repeat (2) @(negedge clk);

    // Q31 decay by beta 7/8, no input spikes, threshold too high to fire.
    write_reg(32'h0014, {16'd28672, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = 32'sd1000;
    dut.V2_q[0] = 32'sd1000;
    $display("before run beta=%h th=%h V1=%0d n_in=%0d",
             dut.beta_scale_q, dut.th1_q, dut.V1_q[0], dut.n_in_q);
    run_step();
    $display("after run state=%d V1=%0d V2=%0d", dut.state, dut.V1_q[0], dut.V2_q[0]);
    if (dut.V1_q[0] !== 32'sd875) begin
      $display("FAIL decay V1 got=%0d expected=875", dut.V1_q[0]); $fatal(1);
    end
    if (dut.V2_q[0] !== 32'sd875) begin
      $display("FAIL decay V2 got=%0d expected=875", dut.V2_q[0]); $fatal(1);
    end

    // Negative voltages decay with sign preserved.
    do_reset();
    write_reg(32'h0014, {16'd28672, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = -32'sd1000;
    dut.V2_q[0] = -32'sd1000;
    run_step();
    if (dut.V1_q[0] !== -32'sd875) begin
      $display("FAIL negative decay V1 got=%0d expected=-875", dut.V1_q[0]); $fatal(1);
    end
    if (dut.V2_q[0] !== -32'sd875) begin
      $display("FAIL negative decay V2 got=%0d expected=-875", dut.V2_q[0]); $fatal(1);
    end

    // beta_scale_q = 32768 is unity in Q15 and must not invert the sign.
    do_reset();
    write_reg(32'h0014, {16'd32768, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = -32'sd1000;
    dut.V2_q[0] = 32'sd1000;
    run_step();
    if (dut.V1_q[0] !== -32'sd1000) begin
      $display("FAIL identity V1 got=%0d expected=-1000", dut.V1_q[0]); $fatal(1);
    end
    if (dut.V2_q[0] !== 32'sd1000) begin
      $display("FAIL identity V2 got=%0d expected=1000", dut.V2_q[0]); $fatal(1);
    end

    // Int32 clamp and threshold reset. A beta one LSB above unity grows the
    // decay above the int32 range, so the wide next-state must saturate.
    do_reset();
    write_reg(32'h0014, {16'd32769, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = INT32_MAX;
    run_step();
    if (dut.V1_q[0] !== 32'sd2147450880) begin
      $display("FAIL clamp/reset got=%h expected=%h", dut.V1_q[0], 32'sh7fff8000); $fatal(1);
    end
    if (dut.h_mask_q[0] !== 1'b1) begin
      $display("FAIL clamp/reset mask bit not set"); $fatal(1);
    end

    // A large positive voltage with beta 7/8 fires, resets and stays inside
    // the signed 32-bit range.
    do_reset();
    write_reg(32'h0014, {16'd32767, 16'd0});
    write_reg(32'h0018, {16'd100, 16'd100});
    dut.V1_q[0] = INT32_MAX;
    run_step();
    if (dut.V1_q[0] !== 32'h7ffeff9b) begin
      $display("FAIL threshold reset got=%h expected=%h", dut.V1_q[0], 32'h7ffeff9b); $fatal(1);
    end
    if (dut.h_mask_q[0] !== 1'b1) begin
      $display("FAIL threshold reset mask bit not set"); $fatal(1);
    end

    $display("INT32 DATAPATH PASS");
    $finish;
  end
endmodule
