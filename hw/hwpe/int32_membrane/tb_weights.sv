// Directed TCDM testbench for the int32 HWPE weight path.
//
// This drives the real four-port TCDM request/response interface of snn_hwpe.
// It models a small word-addressed memory, answers every granted read one
// clock later, and serves:
//   - the spike-list index reads in FETCH_SPIKES,
//   - the packed four-int8 weight rows in ACCUM_L1,
//   - the three-port Layer-2 rows in ACCUM_L2.
//
// The same directed scenario is instantiated twice, once with WEIGHTS_0213 set
// to 1 and once with it cleared, so the byte permutation is checked in both
// orders. The bench builds all weight data itself and depends on no external
// memory model.
`timescale 1ns/1ps

module tb_weights_harness #(
  parameter bit WEIGHTS_0213 = 1'b0,
  parameter int ID           = 0
) (
  input logic clk,
  input logic rst_ni
);
  // Byte addresses for the three regions. Kept inside the 16-bit word index
  // used by the memory model so the regions cannot alias.
  localparam logic [31:0] SPIKE_PTR = 32'h0000_1000;
  localparam logic [31:0] W1_PTR    = 32'h0001_0000;
  localparam logic [31:0] W2_PTR    = 32'h0002_0000;

  localparam longint INT32_MAX = 64'sd2147483647;
  localparam longint INT32_MIN = -64'sd2147483648;
  localparam longint PRELOAD   = 64'sd2147483547; // INT32_MAX - 100
  localparam int     N_IN      = 3;
  localparam int     TH1       = 20;
  localparam int     TH2       = 100;

  logic        periph_req   = 0;
  logic        periph_wen   = 1;
  logic [31:0] periph_add   = 0;
  logic [31:0] periph_wdata = 0;
  wire         periph_gnt;
  wire  [31:0] periph_rdata;
  wire         periph_valid;
  wire         evt;

  logic [3:0]       tcdm_req;
  logic [3:0]       tcdm_gnt;
  logic [3:0][31:0] tcdm_add;
  logic [3:0]       tcdm_wen;
  logic [3:0][3:0]  tcdm_be;
  logic [3:0][31:0] tcdm_wdata;
  logic [3:0]       tcdm_r_valid;
  logic [3:0][31:0] tcdm_r_data;

  logic [3:0]       rsp_valid_q;
  logic [3:0][31:0] rsp_data_q;

  logic [31:0] mem [0:65535];
  logic [15:0] spike_idx [0:7];

  logic done = 0;

  snn_hwpe #(.WEIGHTS_0213(WEIGHTS_0213)) dut (
    .clk_i(clk), .rst_ni(rst_ni), .evt_o(evt),
    .tcdm_req_o(tcdm_req), .tcdm_gnt_i(tcdm_gnt), .tcdm_add_o(tcdm_add),
    .tcdm_wen_o(tcdm_wen), .tcdm_be_o(tcdm_be), .tcdm_wdata_o(tcdm_wdata),
    .tcdm_r_valid_i(tcdm_r_valid), .tcdm_r_data_i(tcdm_r_data),
    .periph_req_i(periph_req), .periph_gnt_o(periph_gnt),
    .periph_add_i(periph_add), .periph_wen_i(periph_wen),
    .periph_be_i(4'hF), .periph_wdata_i(periph_wdata),
    .periph_r_data_o(periph_rdata), .periph_r_valid_o(periph_valid)
  );

  // Grant every requested port in the same cycle.
  assign tcdm_gnt = tcdm_req;

  // One-cycle read response. At most one outstanding read per port is
  // guaranteed by the engine, so a single register per port is enough.
  assign tcdm_r_valid = rsp_valid_q;
  assign tcdm_r_data  = rsp_data_q;

  always_ff @(posedge clk or negedge rst_ni) begin
    if (!rst_ni) begin
      rsp_valid_q <= 4'd0;
      rsp_data_q  <= '0;
    end else begin
      for (int p = 0; p < 4; p++) begin
        if (tcdm_req[p] && tcdm_gnt[p]) begin
          rsp_valid_q[p] <= 1'b1;
          rsp_data_q[p]  <= mem[tcdm_add[p][17:2]];
        end else begin
          rsp_valid_q[p] <= 1'b0;
        end
      end
    end
  end

  // ---------------------------------------------------------------------
  // Directed weight functions. Each word holds four int8 weights for four
  // consecutive lanes. pack_word applies the byte order the engine expects.
  // ---------------------------------------------------------------------
  function automatic int w1_val(input int sp, input int n);
    case (n)
      0:       return 10;      // 30, fires
      1:       return sp + 1;  // 6, does not fire
      2:       return -10;     // -30, does not fire
      10:      return 50;      // 150, fires
      20:      return 7;       // 21, fires by one count
      21:      return 6;       // 18, does not fire
      30:      return -100;    // -300, does not fire
      63:      return 127;     // pushes the preloaded lane over INT32_MAX
      default: return 0;
    endcase
  endfunction

  function automatic int w2_val(input int h, input int l);
    case (l)
      0:       return 40;
      1:       return 20;
      2:       return (h == 0) ? 120 : 0;
      3:       return -50;
      4:       return 30;
      11:      return 100;
      default: return 0;
    endcase
  endfunction

  // Place four logical lane weights into the raw word byte order.
  // lane b is the b-th of the four neurons covered by this word.
  function automatic logic [31:0] pack_word(
      input int v0, input int v1, input int v2, input int v3);
    logic [7:0] r0, r1, r2, r3;
    begin
      r0 = v0[7:0];
      r3 = v3[7:0];
      if (WEIGHTS_0213) begin
        r1 = v2[7:0];
        r2 = v1[7:0];
      end else begin
        r1 = v1[7:0];
        r2 = v2[7:0];
      end
      pack_word = {r3, r2, r1, r0};
    end
  endfunction

  // ---------------------------------------------------------------------
  // Memory construction.
  // ---------------------------------------------------------------------
  task automatic init_mem;
    for (int i = 0; i < 65536; i++) mem[i] = 32'd0;

    spike_idx[0] = 16'd3;
    spike_idx[1] = 16'd17;
    spike_idx[2] = 16'd42;
    for (int i = 3; i < 8; i++) spike_idx[i] = 16'd0;

    // Four 32-bit words, each carrying two 16-bit spike indices.
    for (int p = 0; p < 4; p++) begin
      mem[(SPIKE_PTR + p * 4) >> 2] =
          {spike_idx[2 * p + 1], spike_idx[2 * p]};
    end

    // Layer-1 rows, one 64-byte row per selected spike index. The address
    // uses the spike index itself, not its position in the list.
    for (int sp = 0; sp < N_IN; sp++) begin
      int idx = spike_idx[sp];
      for (int beat = 0; beat < 4; beat++) begin
        for (int p = 0; p < 4; p++) begin
          int n0 = beat * 16 + p * 4;
          logic [31:0] word;
          word = pack_word(w1_val(sp, n0), w1_val(sp, n0 + 1),
                           w1_val(sp, n0 + 2), w1_val(sp, n0 + 3));
          mem[(W1_PTR + idx * 64 + beat * 16 + p * 4) >> 2] = word;
        end
      end
    end

    // Layer-2 rows, 12 bytes per hidden neuron over three ports.
    for (int h = 0; h < 64; h++) begin
      for (int p = 0; p < 3; p++) begin
        int l0 = p * 4;
        logic [31:0] word;
        word = pack_word(w2_val(h, l0), w2_val(h, l0 + 1),
                         w2_val(h, l0 + 2), w2_val(h, l0 + 3));
        mem[(W2_PTR + h * 12 + p * 4) >> 2] = word;
      end
    end
  endtask

  // ---------------------------------------------------------------------
  // APB helpers.
  // ---------------------------------------------------------------------
  task automatic write_reg(input logic [31:0] addr, input logic [31:0] data);
    periph_req   = 1'b1;
    periph_wen   = 1'b0;
    periph_add   = addr;
    periph_wdata = data;
    @(negedge clk);
    periph_req = 1'b0;
    repeat (2) @(negedge clk);
  endtask

  task automatic check_reg(
      input logic [31:0] addr, input logic [31:0] expected,
      input string label);
    periph_req = 1'b1;
    periph_wen = 1'b1;
    periph_add = addr;
    @(negedge clk);
    repeat (2) @(negedge clk);
    if (periph_rdata !== expected) begin
      $display("FAIL id=%0d mode=%0d %s addr=%h got=%h expected=%h",
               ID, WEIGHTS_0213, label, addr, periph_rdata, expected);
      $fatal(1);
    end
    periph_req = 1'b0;
    repeat (1) @(negedge clk);
  endtask

  // ---------------------------------------------------------------------
  // Golden checks.
  // ---------------------------------------------------------------------
  longint exp_v1 [0:63];
  longint exp_v2 [0:11];
  logic [63:0] exp_mask;
  logic [10:0] exp_spikes;
  logic [7:0]  exp_cnt [0:10];

  task automatic build_expectations;
    exp_mask   = 64'd0;
    exp_spikes = 11'd0;
    for (int i = 0; i < 11; i++) exp_cnt[i] = 0;

    for (int n = 0; n < 64; n++) begin
      longint wide = 0;
      for (int sp = 0; sp < N_IN; sp++) wide += w1_val(sp, n);
      if (n == 63) wide += PRELOAD;

      // Clamp once at FIRE before the threshold test.
      if (wide > INT32_MAX) wide = INT32_MAX;
      if (wide < INT32_MIN) wide = INT32_MIN;

      exp_mask[n] = 1'b0;
      if (wide > TH1) begin
        exp_mask[n] = 1'b1;
        wide = wide - TH1;
      end
      exp_v1[n] = wide;
    end

    for (int l = 0; l < 12; l++) begin
      longint wide = 0;
      for (int h = 0; h < 64; h++) begin
        if (exp_mask[h]) wide += w2_val(h, l);
      end
      if (wide > INT32_MAX) wide = INT32_MAX;
      if (wide < INT32_MIN) wide = INT32_MIN;
      // Lane 11 is padding: accumulated but never tested or counted.
      if (l < 11 && wide > TH2) begin
        exp_spikes[l] = 1'b1;
        exp_cnt[l]    = 1;
        wide           = wide - TH2;
      end
      exp_v2[l] = wide;
    end
  endtask

  task automatic check_all;
    logic [31:0] exp32;

    build_expectations();

    // Spike list was consumed exactly as programmed.
    for (int i = 0; i < N_IN; i++) begin
      if (dut.spike_buf_q[i] !== spike_idx[i]) begin
        $display("FAIL id=%0d mode=%0d spike_buf[%0d]=%h expected=%h",
                 ID, WEIGHTS_0213, i, dut.spike_buf_q[i], spike_idx[i]);
        $fatal(1);
      end
    end

    // Hidden voltages and firing mask.
    for (int n = 0; n < 64; n++) begin
      exp32 = exp_v1[n][31:0];
      check_reg(32'h0100 + n * 4, exp32, $sformatf("V1[%0d]", n));
    end

    // Layer-2 voltages, out_spikes and counters.
    for (int l = 0; l < 12; l++) begin
      exp32 = exp_v2[l][31:0];
      check_reg(32'h0200 + l * 4, exp32, $sformatf("V2[%0d]", l));
    end

    check_reg(32'h0020, {21'd0, exp_spikes}, "OUT_SPIKES");
    check_reg(32'h0030, exp_mask[31:0], "H_FIRED[31:0]");
    check_reg(32'h0034, exp_mask[63:32], "H_FIRED[63:32]");
    check_reg(32'h0024, {exp_cnt[3], exp_cnt[2], exp_cnt[1], exp_cnt[0]},
              "OUT_CNT[3:0]");
    check_reg(32'h0028, {exp_cnt[7], exp_cnt[6], exp_cnt[5], exp_cnt[4]},
              "OUT_CNT[7:4]");
    check_reg(32'h002C, {8'd0, exp_cnt[10], exp_cnt[9], exp_cnt[8]},
              "OUT_CNT[10:8]");

    // The consumed mask is drained to zero after ACCUM_L2.
    if (dut.h_mask_q !== 64'd0) begin
      $display("FAIL id=%0d mode=%0d h_mask_q=%h expected=0",
               ID, WEIGHTS_0213, dut.h_mask_q);
      $fatal(1);
    end

    // A directed recap of the interesting decisions.
    if (exp_mask[0] !== 1'b1 || exp_mask[1] !== 1'b0 ||
        exp_mask[2] !== 1'b0 || exp_mask[10] !== 1'b1 ||
        exp_mask[20] !== 1'b1 || exp_mask[21] !== 1'b0 ||
        exp_mask[30] !== 1'b0 || exp_mask[63] !== 1'b1) begin
      $display("FAIL id=%0d mode=%0d golden mask inconsistent", ID, WEIGHTS_0213);
      $fatal(1);
    end
    if (exp_v1[63] !== INT32_MAX - TH1) begin
      $display("FAIL id=%0d mode=%0d clamp expected %0d got %0d",
               ID, WEIGHTS_0213, INT32_MAX - TH1, exp_v1[63]);
      $fatal(1);
    end
    if (exp_spikes !== 11'h015) begin
      $display("FAIL id=%0d mode=%0d out_spikes golden %h", ID, WEIGHTS_0213,
               exp_spikes);
      $fatal(1);
    end
  endtask

  // ---------------------------------------------------------------------
  // Test sequence.
  // ---------------------------------------------------------------------
  initial begin
    wait (rst_ni == 1'b1);
    repeat (3) @(negedge clk);

    init_mem();

    write_reg(32'h0008, SPIKE_PTR);
    write_reg(32'h000C, W1_PTR);
    write_reg(32'h0010, W2_PTR);
    write_reg(32'h0014, {16'd32768, N_IN[15:0]});      // beta 1.0, 3 spikes
    write_reg(32'h0018, {16'(TH2), 16'(TH1)});         // th2 upper, th1 lower

    // Preload one hidden lane so the row sum crosses INT32_MAX and the FIRE
    // clamp has to saturate exactly once.
    write_reg(32'h0100 + 63 * 4, PRELOAD[31:0]);

    write_reg(32'h0000, 32'd1);                        // start step

    begin : wait_done
      bit seen = 1'b0;
      for (int t = 0; t < 4000; t++) begin
        @(negedge clk);
        if (evt) begin
          seen = 1'b1;
          break;
        end
      end
      if (!seen) begin
        $display("FAIL id=%0d mode=%0d timeout, state=%0d",
                 ID, WEIGHTS_0213, dut.state);
        $fatal(1);
      end
    end

    repeat (2) @(negedge clk);
    if (dut.state !== 3'd0) begin
      $display("FAIL id=%0d mode=%0d did not return to IDLE", ID, WEIGHTS_0213);
      $fatal(1);
    end

    check_all();

    $display("WEIGHTS_0213=%0d HARNESS PASS", WEIGHTS_0213);
    done = 1'b1;
  end
endmodule


module tb_weights;
  logic clk = 0;
  always #5 clk = ~clk;
  logic rst_n = 0;

  tb_weights_harness #(.WEIGHTS_0213(1'b1), .ID(1)) u_mode1 (
    .clk(clk), .rst_ni(rst_n)
  );

  tb_weights_harness #(.WEIGHTS_0213(1'b0), .ID(0)) u_mode0 (
    .clk(clk), .rst_ni(rst_n)
  );

  initial begin
    rst_n = 1'b0;
    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    wait (u_mode1.done && u_mode0.done);
    repeat (2) @(negedge clk);
    $display("INT32 WEIGHTS PASS");
    $finish;
  end
endmodule
