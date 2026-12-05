// Directed tests for Q31 decay, negative voltages, the beta 32768 identity case,
// int32 clamp and threshold reset.
//
// A minimal TCDM model grants every request and returns zero data one clock
// later, so a step that fires can drain ACCUM_L2 and FIRE_L2 and reach DONE.
// Every step is polled to IDLE with a cycle limit and must raise the DONE event
// exactly once, so a case cannot pass while the engine is stuck.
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

  logic [3:0]        tcdm_req;
  logic [3:0]        tcdm_gnt;
  logic [3:0][31:0]  tcdm_add;
  logic [3:0]        tcdm_wen;
  logic [3:0][3:0]   tcdm_be;
  logic [3:0][31:0]  tcdm_wdata;
  logic [3:0]        tcdm_r_valid;
  logic [3:0][31:0]  tcdm_r_data;

  logic [3:0] rsp_valid_q;

  snn_hwpe dut (
    .clk_i(clk), .rst_ni(rst_n), .evt_o(evt),
    .tcdm_req_o(tcdm_req), .tcdm_gnt_i(tcdm_gnt), .tcdm_add_o(tcdm_add),
    .tcdm_wen_o(tcdm_wen), .tcdm_be_o(tcdm_be), .tcdm_wdata_o(tcdm_wdata),
    .tcdm_r_valid_i(tcdm_r_valid), .tcdm_r_data_i(tcdm_r_data),
    .periph_req_i(periph_req), .periph_gnt_o(periph_gnt),
    .periph_add_i(periph_add), .periph_wen_i(periph_wen),
    .periph_be_i(4'hF), .periph_wdata_i(periph_wdata),
    .periph_r_data_o(periph_rdata), .periph_r_valid_o(periph_valid)
  );

  // Minimal memory model: grant every request and return zero one cycle later.
  assign tcdm_gnt     = tcdm_req;
  assign tcdm_r_valid = rsp_valid_q;
  assign tcdm_r_data  = '0;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rsp_valid_q <= 4'd0;
    end else begin
      for (int p = 0; p < 4; p++) rsp_valid_q[p] <= tcdm_req[p] && tcdm_gnt[p];
    end
  end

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

  function automatic longint decay_ref(input longint v, input int beta);
    decay_ref = (v * (longint'(beta) << 16) + (64'sd1 << 30)) >>> 31;
  endfunction

  // Start one step, wait for exactly one DONE event and a return to IDLE.
  task automatic run_step(input string label);
    bit seen = 1'b0;
    int done_count = 0;
    write_reg(32'h0000, 32'd1);
    for (int t = 0; t < 400; t++) begin
      @(negedge clk);
      if (evt) done_count++;
      if (done_count > 0 && dut.state == 3'd0) begin
        seen = 1'b1;
        break;
      end
    end
    if (!seen) begin
      $display("FAIL %s did not return to IDLE, state=%0d done_count=%0d",
               label, dut.state, done_count);
      $fatal(1);
    end
    if (done_count != 1) begin
      $display("FAIL %s raised the DONE event %0d times, expected once",
               label, done_count);
      $fatal(1);
    end
  endtask

  initial begin
    logic signed [31:0] exp32;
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
    run_step("decay");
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
    run_step("negative decay");
    if (dut.V1_q[0] !== -32'sd875) begin
      $display("FAIL negative decay V1 got=%0d expected=-875", dut.V1_q[0]); $fatal(1);
    end
    if (dut.V2_q[0] !== -32'sd875) begin
      $display("FAIL negative decay V2 got=%0d expected=-875", dut.V2_q[0]); $fatal(1);
    end

    // Every lane decays, and the Q31 rounding constant matters. V1[0] and
    // V1[1] use 1001, whose exact scaled value is 875.875, so a missing round
    // reads 875 and the specified path reads 876. A decay loop that only
    // touches the first lane of each 16-lane group leaves the other lanes
    // unchanged and fails here.
    do_reset();
    write_reg(32'h0014, {16'd28672, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = 32'sd1001;
    dut.V1_q[1] = 32'sd1001;
    for (int n = 2; n < 64; n++) dut.V1_q[n] = 1001 + n * 137 - 5000;
    for (int l = 0; l < 12; l++) dut.V2_q[l] = -2001 + l * 137;
    run_step("all-lane decay");
    // The expected values are recreated from the preloads so they are
    // independent of the committed result.
    if (dut.V1_q[0] !== 32'sd876 || dut.V1_q[1] !== 32'sd876) begin
      $display("FAIL rounding V1[0]=%0d V1[1]=%0d expected=876", dut.V1_q[0], dut.V1_q[1]);
      $fatal(1);
    end
    for (int n = 2; n < 64; n++) begin
      exp32 = 32'(decay_ref(64'(1001 + n * 137 - 5000), 28672));
      if (dut.V1_q[n] !== exp32) begin
        $display("FAIL all-lane decay V1[%0d] got=%0d expected=%0d",
                 n, dut.V1_q[n], exp32);
        $fatal(1);
      end
    end
    for (int l = 0; l < 12; l++) begin
      exp32 = 32'(decay_ref(64'(-2001 + l * 137), 28672));
      if (dut.V2_q[l] !== exp32) begin
        $display("FAIL all-lane decay V2[%0d] got=%0d expected=%0d",
                 l, dut.V2_q[l], exp32);
        $fatal(1);
      end
    end

    // beta_scale_q = 32768 is unity in Q15 and must not invert the sign.
    do_reset();
    write_reg(32'h0014, {16'd32768, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = -32'sd1000;
    dut.V2_q[0] = 32'sd1000;
    run_step("identity");
    if (dut.V1_q[0] !== -32'sd1000) begin
      $display("FAIL identity V1 got=%0d expected=-1000", dut.V1_q[0]); $fatal(1);
    end
    if (dut.V2_q[0] !== 32'sd1000) begin
      $display("FAIL identity V2 got=%0d expected=1000", dut.V2_q[0]); $fatal(1);
    end

    // A value just below the int32 limit is inside the clamp range and must
    // not be saturated. The threshold then subtracts exactly th1.
    do_reset();
    write_reg(32'h0014, {16'd32768, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = 32'sd2147483500;
    run_step("below-clamp band");
    if (dut.V1_q[0] !== 32'sd2147450733) begin
      $display("FAIL below-clamp band got=%h expected=%h",
               dut.V1_q[0], 32'h7fff7f6d); $fatal(1);
    end
    if (dut.h_fired_q[0] !== 1'b1) begin
      $display("FAIL below-clamp band did not fire"); $fatal(1);
    end

    // The threshold comparison is strict, so a voltage exactly equal to th1
    // must not fire and must not be reset.
    do_reset();
    write_reg(32'h0014, {16'd32768, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd100});
    dut.V1_q[0] = 32'sd100;
    run_step("threshold equality");
    if (dut.V1_q[0] !== 32'sd100) begin
      $display("FAIL threshold equality V1 got=%0d expected=100", dut.V1_q[0]);
      $fatal(1);
    end
    if (dut.h_fired_q[0] !== 1'b0) begin
      $display("FAIL threshold equality fired at equality"); $fatal(1);
    end

    // Int32 clamp and threshold reset. A beta one LSB above unity grows the
    // decay above the int32 range, so the wide next-state must saturate.
    do_reset();
    write_reg(32'h0014, {16'd32769, 16'd0});
    write_reg(32'h0018, {16'd32767, 16'd32767});
    dut.V1_q[0] = INT32_MAX;
    run_step("clamp");
    if (dut.V1_q[0] !== 32'sd2147450880) begin
      $display("FAIL clamp/reset got=%h expected=%h", dut.V1_q[0], 32'sh7fff8000); $fatal(1);
    end
    if (dut.h_fired_q[0] !== 1'b1) begin
      $display("FAIL clamp/reset mask bit not set"); $fatal(1);
    end

    // A large positive voltage with beta 7/8 fires, resets and stays inside
    // the signed 32-bit range.
    do_reset();
    write_reg(32'h0014, {16'd32767, 16'd0});
    write_reg(32'h0018, {16'd100, 16'd100});
    dut.V1_q[0] = INT32_MAX;
    run_step("threshold reset");
    if (dut.V1_q[0] !== 32'h7ffeff9b) begin
      $display("FAIL threshold reset got=%h expected=%h", dut.V1_q[0], 32'h7ffeff9b); $fatal(1);
    end
    if (dut.h_fired_q[0] !== 1'b1) begin
      $display("FAIL threshold reset mask bit not set"); $fatal(1);
    end

    $display("INT32 DATAPATH PASS");
    $finish;
  end
endmodule
