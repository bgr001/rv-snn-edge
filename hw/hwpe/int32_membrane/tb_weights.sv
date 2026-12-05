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
//
// Five phases run in each instance, separated by a reset:
//   1. the weight path, hidden and output firing, and positive saturation,
//   2. output counter saturation at 255 over 256 firing steps,
//   3. a spike list of 19 entries with a sentinel row after the last entry,
//   4. negative saturation from weight accumulation against a preloaded lane,
//   5. a full address aperture that writes and reads all 76 state lanes.
`timescale 1ns/1ps

module tb_weights_harness #(
  parameter bit WEIGHTS_0213 = 1'b0,
  parameter bit GRANT_STALL  = 1'b0,
  parameter int ID           = 0
) (
  input  logic clk,
  input  logic rst_ni,
  output logic soft_rst_req = 1'b0
);
  // Byte addresses for the three regions. All three fit inside the 18-bit
  // word index used by the memory model, and the guard rejects anything above
  // the modelled range.
  localparam logic [31:0] SPIKE_PTR = 32'h0000_1000;
  localparam logic [31:0] W1_PTR    = 32'h0001_0000;
  localparam logic [31:0] W2_PTR    = 32'h0002_0000;

  localparam longint INT32_MAX = 64'sd2147483647;
  localparam longint INT32_MIN = -64'sd2147483648;
  localparam longint PRELOAD   = 64'sd2147483547; // INT32_MAX - 100
  localparam int     N_IN      = 3;
  localparam int     TH1       = 20;
  localparam int     TH2       = 100;

  // Refill phase: 19 listed spikes, a sentinel at position 19 and four
  // padding positions, so the final batch carries three real entries.
  localparam int     N_REFILL      = 19;
  localparam int     SENTINEL_POS  = 19;
  localparam int     SENTINEL_W    = 7;
  localparam int     N_REFILL_LIST = 24;

  // Negative phase preload: INT32_MIN + 300. One row per input spike adds
  // -127 to lane 0, so four spikes take the wide sum 208 below INT32_MIN.
  localparam logic [31:0] NEG_PRELOAD = 32'h8000_012C;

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

  // 256 K words (1 MiB) addressed by tcdm_add[19:2]. The earlier 64 K-word
  // model masked address bit 18 and above, so a pointer change of 0x40000 read
  // the same cell. The model now spans that bit, and the guard below rejects
  // any address above the modelled range.
  localparam int MEM_WORDS = 262144;
  logic [31:0] mem [0:MEM_WORDS-1];
  logic [15:0] spike_idx [0:7];

  // Rotating partial grants. With GRANT_STALL one port is withheld each cycle,
  // so the engine has to keep req_pending/rem_mask set across retries.
  logic [3:0] grant_mask_q;
  wire  [3:0] tcdm_gnt_eff = tcdm_req & grant_mask_q;

  logic done = 0;

  // Spike fetch address monitor. It is cleared by reset, so each phase starts
  // counting its own FETCH_SPIKES batches.
  int          fetch_seen;
  logic [31:0] fetch_addr [0:7];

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

  // Grant every requested port in the same cycle unless the stall mode is on.
  assign tcdm_gnt = tcdm_gnt_eff;

  // One-cycle read response. At most one outstanding read per port is
  // guaranteed by the engine, so a single register per port is enough.
  assign tcdm_r_valid = rsp_valid_q;
  assign tcdm_r_data  = rsp_data_q;

  always_ff @(posedge clk or negedge rst_ni) begin
    if (!rst_ni) begin
      rsp_valid_q <= 4'd0;
      rsp_data_q  <= '0;
      grant_mask_q <= GRANT_STALL ? 4'b1110 : 4'b1111;
    end else begin
      if (GRANT_STALL) grant_mask_q <= {grant_mask_q[2:0], grant_mask_q[3]};
      else             grant_mask_q <= 4'b1111;

      for (int p = 0; p < 4; p++) begin
        if (tcdm_req[p] && tcdm_gnt[p]) begin
          if (tcdm_add[p][31:20] != 12'd0) begin
            $display("FAIL id=%0d mode=%0d TCDM address %h above the modelled range",
                     ID, WEIGHTS_0213, tcdm_add[p]);
            $fatal(1);
          end
          if (tcdm_add[p][1:0] != 2'b00) begin
            $display("FAIL id=%0d mode=%0d unaligned TCDM address %h",
                     ID, WEIGHTS_0213, tcdm_add[p]);
            $fatal(1);
          end
          rsp_valid_q[p] <= 1'b1;
          rsp_data_q[p]  <= mem[tcdm_add[p][19:2]];
        end else begin
          rsp_valid_q[p] <= 1'b0;
        end
      end
    end
  end

  // Capture the first address of every spike batch while the engine accepts
  // the requests for it.
  always_ff @(posedge clk or negedge rst_ni) begin
    if (!rst_ni) begin
      fetch_seen <= 0;
    end else if (dut.state == 3'd2 && !dut.fetch_wait_r_q && dut.beat_granted) begin
      if (fetch_seen < 8) fetch_addr[fetch_seen] <= tcdm_add[0];
      fetch_seen <= fetch_seen + 1;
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
      11:      return 120;  // padding lane: accumulates above TH2 but must not fire
      default: return 0;
    endcase
  endfunction

  // Small signed pattern keyed by the spike index, so every listed index has
  // a distinct row and a missing or repeated index changes the sum.
  function automatic int w1_refill(input int idx, input int n);
    return ((idx * 7 + n * 3) % 5) - 2;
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
    for (int i = 0; i < MEM_WORDS; i++) mem[i] = 32'd0;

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

  // 24 spike-list positions: 0..18 are real, position 19 is the sentinel whose
  // row is built below, and positions 20..23 have empty rows. The list occupies
  // 12 words, so the final fetch batch reads positions 16..23.
  task automatic init_mem_refill;
    for (int i = 0; i < MEM_WORDS; i++) mem[i] = 32'd0;

    for (int p = 0; p < (N_REFILL_LIST / 2); p++) begin
      mem[(SPIKE_PTR + p * 4) >> 2] = {16'(2 * p + 1), 16'(2 * p)};
    end

    for (int idx = 0; idx < N_REFILL; idx++) begin
      for (int beat = 0; beat < 4; beat++) begin
        for (int p = 0; p < 4; p++) begin
          int n0 = beat * 16 + p * 4;
          logic [31:0] word;
          word = pack_word(w1_refill(idx, n0), w1_refill(idx, n0 + 1),
                           w1_refill(idx, n0 + 2), w1_refill(idx, n0 + 3));
          mem[(W1_PTR + idx * 64 + beat * 16 + p * 4) >> 2] = word;
        end
      end
    end

    // Sentinel row: every lane gets SENTINEL_W. If the engine used the
    // over-fetched position 19, every hidden voltage would rise by that value.
    for (int beat = 0; beat < 4; beat++) begin
      for (int p = 0; p < 4; p++) begin
        mem[(W1_PTR + SENTINEL_POS * 64 + beat * 16 + p * 4) >> 2] =
            pack_word(SENTINEL_W, SENTINEL_W, SENTINEL_W, SENTINEL_W);
      end
    end
  endtask

  // Four input spikes at indices 5, 6, 7 and 8. Beat 0 of each row covers
  // lanes 0..15, so the port 0 byte 0 adds -127 to lane 0 once per spike.
  task automatic init_mem_negative;
    for (int i = 0; i < MEM_WORDS; i++) mem[i] = 32'd0;
    for (int p = 0; p < 2; p++) begin
      mem[(SPIKE_PTR + p * 4) >> 2] = {16'(2 * p + 6), 16'(2 * p + 5)};
    end
    for (int idx = 5; idx < 9; idx++) begin
      mem[(W1_PTR + idx * 64) >> 2] = pack_word(-127, 0, 0, 0);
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
    bit valid = 1'b0;
    periph_req = 1'b1;
    periph_wen = 1'b1;
    periph_add = addr;
    @(negedge clk);
    for (int t = 0; t < 8; t++) begin
      if (periph_valid) begin
        valid = 1'b1;
        break;
      end
      @(negedge clk);
    end
    if (!valid) begin
      $display("FAIL id=%0d mode=%0d %s addr=%h read valid timeout",
               ID, WEIGHTS_0213, label, addr);
      $fatal(1);
    end
    if (periph_rdata !== expected) begin
      $display("FAIL id=%0d mode=%0d %s addr=%h got=%h expected=%h",
               ID, WEIGHTS_0213, label, addr, periph_rdata, expected);
      $fatal(1);
    end
    periph_req = 1'b0;
    repeat (1) @(negedge clk);
  endtask

  task automatic wait_done(input string label);
    bit seen = 1'b0;
    for (int t = 0; t < 4000; t++) begin
      @(negedge clk);
      if (evt) begin
        seen = 1'b1;
        break;
      end
    end
    if (!seen) begin
      $display("FAIL id=%0d mode=%0d timeout in %s, state=%0d",
               ID, WEIGHTS_0213, label, dut.state);
      $fatal(1);
    end
    repeat (2) @(negedge clk);
    if (dut.state !== 3'd0) begin
      $display("FAIL id=%0d mode=%0d did not return to IDLE after %s",
               ID, WEIGHTS_0213, label);
      $fatal(1);
    end
  endtask

  task automatic step_once(input string label);
    write_reg(32'h0000, 32'd1);
    wait_done(label);
  endtask

  // Each instance owns its reset line, so one instance can reset without
  // disturbing the other.
  task automatic do_soft_reset;
    soft_rst_req = 1'b1;
    repeat (4) @(negedge clk);
    soft_rst_req = 1'b0;
    repeat (4) @(negedge clk);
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
      // Lane 11 is padding: it is accumulated and its value is checked, but it
      // is never thresholded, fired or counted.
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

    // Directed padding case: lane 11 accumulates above TH2 and must keep the
    // full accumulated value instead of being thresholded.
    if (exp_v2[11] <= TH2) begin
      $display("FAIL id=%0d mode=%0d padding lane did not exceed TH2 (%0d)",
               ID, WEIGHTS_0213, exp_v2[11]);
      $fatal(1);
    end
  endtask

  // ---------------------------------------------------------------------
  // Phase 1: weight path, hidden firing, output firing, positive clamp.
  // ---------------------------------------------------------------------
  task automatic run_weight_phase;
    init_mem();

    write_reg(32'h0008, SPIKE_PTR);
    write_reg(32'h000C, W1_PTR);
    write_reg(32'h0010, W2_PTR);
    write_reg(32'h0014, {16'd32768, N_IN[15:0]});      // beta 1.0, 3 spikes
    write_reg(32'h0018, {16'(TH2), 16'(TH1)});         // th2 upper, th1 lower

    // Preload one hidden lane so the row sum crosses INT32_MAX and the FIRE
    // clamp has to saturate exactly once.
    write_reg(32'h0100 + 63 * 4, PRELOAD[31:0]);

    step_once("weights");

    check_all();
  endtask

  // ---------------------------------------------------------------------
  // Phase 2: output counter saturation at 8 bits.
  //
  // With identity decay, th2 = 1 and V2[0] preloaded to 257, the lane fires on
  // every step while V2[0] > 1. Steps 1..256 all fire, so the counter would
  // reach 256 without the saturation. After 255 steps V2[0] is 2 and the
  // counter is 255. The 256th step fires and must stay at 255, and the 257th
  // step does not fire because V2[0] is 1.
  // ---------------------------------------------------------------------
  task automatic run_counter_phase;
    init_mem();

    write_reg(32'h0008, SPIKE_PTR);
    write_reg(32'h0014, {16'd32768, 16'd0});           // beta 1.0, no spikes
    write_reg(32'h0018, {16'd1, 16'd1});               // th2 = 1, th1 = 1
    write_reg(32'h0200, 32'd257);
    check_reg(32'h0200, 32'd257, "V2[0] preload");

    for (int i = 0; i < 255; i++) step_once("counter fill");
    check_reg(32'h0200, 32'd2, "V2[0] after 255 steps");
    check_reg(32'h0024, 32'h0000_00FF, "OUT_CNT[0] after 255 steps");
    check_reg(32'h0020, 32'h0000_0001, "OUT_SPIKES after 255 steps");

    // The 256th firing step would make an unsaturated counter reach 256.
    step_once("counter boundary");
    check_reg(32'h0200, 32'd1, "V2[0] after 256 steps");
    check_reg(32'h0024, 32'h0000_00FF, "OUT_CNT[0] saturates at 255");
    check_reg(32'h0020, 32'h0000_0001, "OUT_SPIKES after 256 steps");

    // One more step does not fire, so the counter must stay at 255.
    step_once("counter hold");
    check_reg(32'h0200, 32'd1, "V2[0] after 257 steps");
    check_reg(32'h0024, 32'h0000_00FF, "OUT_CNT[0] stays at 255");
    check_reg(32'h0020, 32'h0000_0000, "OUT_SPIKES after non-firing step");

    // The membrane stayed inside range for the whole phase.
    for (int n = 0; n < 64; n++) begin
      check_reg(32'h0100 + n * 4, 32'd0, $sformatf("V1[%0d] counter", n));
    end
    for (int l = 1; l < 12; l++) begin
      check_reg(32'h0200 + l * 4, 32'd0, $sformatf("V2[%0d] counter", l));
    end
  endtask

  // ---------------------------------------------------------------------
  // Phase 3: spike buffer refill beyond eight indices.
  //
  // The 19 listed spikes are positions 0..18, so FETCH_SPIKES runs three
  // times: 8 at offset 0, 8 at offset 16 and 8 at offset 32. The engine only
  // uses positions 16..18 from the last batch. Position 19 carries a sentinel
  // index whose row adds 7 to every lane, and positions 20..23 have empty
  // rows. The hidden voltages must equal the sum of the 19 listed rows.
  // ---------------------------------------------------------------------
  task automatic run_refill_phase;
    logic [31:0] exp32;
    int expect_list [0:7];

    init_mem_refill();
    for (int i = 0; i < 8; i++) expect_list[i] = 16 + i;

    write_reg(32'h0008, SPIKE_PTR);
    write_reg(32'h000C, W1_PTR);
    write_reg(32'h0010, W2_PTR);
    write_reg(32'h0014, {16'd32768, 16'(N_REFILL)});   // beta 1.0, 19 spikes
    write_reg(32'h0018, {16'd100, 16'd32767});         // no hidden or output fire

    step_once("refill");

    // The final fetch batch must come from spike_ptr + 32 bytes.
    if (fetch_seen !== 3) begin
      $display("FAIL id=%0d mode=%0d refill fetch batches %0d expected 3",
               ID, WEIGHTS_0213, fetch_seen);
      $fatal(1);
    end
    if (fetch_addr[0] !== SPIKE_PTR || fetch_addr[1] !== SPIKE_PTR + 32'd16
        || fetch_addr[2] !== SPIKE_PTR + 32'd32) begin
      $display("FAIL id=%0d mode=%0d refill fetch addrs %h %h %h expected %h %h %h",
               ID, WEIGHTS_0213, fetch_addr[0], fetch_addr[1], fetch_addr[2],
               SPIKE_PTR, SPIKE_PTR + 32'd16, SPIKE_PTR + 32'd32);
      $fatal(1);
    end

    // The buffer retains the short final batch, including the sentinel at
    // position 19 and the four padding positions.
    for (int i = 0; i < 8; i++) begin
      if (dut.spike_buf_q[i] !== 16'(expect_list[i])) begin
        $display("FAIL id=%0d mode=%0d refill spike_buf[%0d]=%0d expected=%0d",
                 ID, WEIGHTS_0213, i, dut.spike_buf_q[i], expect_list[i]);
        $fatal(1);
      end
    end

    // Every hidden lane is the sum of exactly the 19 listed rows.
    for (int n = 0; n < 64; n++) begin
      longint wide = 0;
      for (int idx = 0; idx < N_REFILL; idx++) wide += w1_refill(idx, n);
      exp_v1[n] = wide;
      exp32 = wide[31:0];
      check_reg(32'h0100 + n * 4, exp32, $sformatf("V1[%0d] refill", n));
    end

    // No hidden or output neuron fired, so the sentinel row did not land.
    check_reg(32'h0030, 32'd0, "H_FIRED[31:0] refill");
    check_reg(32'h0034, 32'd0, "H_FIRED[63:32] refill");
    check_reg(32'h0020, 32'd0, "OUT_SPIKES refill");
    check_reg(32'h0024, 32'd0, "OUT_CNT[3:0] refill");
    check_reg(32'h0028, 32'd0, "OUT_CNT[7:4] refill");
    check_reg(32'h002C, 32'd0, "OUT_CNT[10:8] refill");
    for (int l = 0; l < 12; l++) begin
      check_reg(32'h0200 + l * 4, 32'd0, $sformatf("V2[%0d] refill", l));
    end
    if (dut.h_mask_q !== 64'd0) begin
      $display("FAIL id=%0d mode=%0d refill h_mask_q=%h expected=0",
               ID, WEIGHTS_0213, dut.h_mask_q);
      $fatal(1);
    end
  endtask

  // ---------------------------------------------------------------------
  // Phase 4: negative saturation from weight accumulation.
  //
  // V1[0] starts at INT32_MIN + 300. Four input rows add -127 each to lane 0,
  // which takes the wide sum to INT32_MIN - 208. A single clamp at FIRE
  // commits 0x80000000 and the threshold test does not fire because th1 is
  // zero. If the sum were kept in 32 bits without the clamp it would wrap to
  // 2147483440, fire and commit that positive value.
  // ---------------------------------------------------------------------
  task automatic run_negative_phase;
    init_mem_negative();

    write_reg(32'h0008, SPIKE_PTR);
    write_reg(32'h000C, W1_PTR);
    write_reg(32'h0010, W2_PTR);
    write_reg(32'h0014, {16'd32768, 16'd4});           // beta 1.0, four spikes
    write_reg(32'h0018, {16'd100, 16'd0});             // th1 = 0, th2 = 100
    write_reg(32'h0100, NEG_PRELOAD);
    check_reg(32'h0100, NEG_PRELOAD, "V1[0] negative preload");

    step_once("negative");

    check_reg(32'h0100, 32'h8000_0000, "V1[0] negative clamp");
    check_reg(32'h0030, 32'd0, "H_FIRED[31:0] negative");
    check_reg(32'h0034, 32'd0, "H_FIRED[63:32] negative");
    check_reg(32'h0020, 32'd0, "OUT_SPIKES negative");
    check_reg(32'h0024, 32'd0, "OUT_CNT[3:0] negative");
    check_reg(32'h0028, 32'd0, "OUT_CNT[7:4] negative");
    check_reg(32'h002C, 32'd0, "OUT_CNT[10:8] negative");
    if (dut.h_mask_q !== 64'd0) begin
      $display("FAIL id=%0d mode=%0d negative h_mask_q=%h expected=0",
               ID, WEIGHTS_0213, dut.h_mask_q);
      $fatal(1);
    end
    for (int n = 1; n < 64; n++) begin
      check_reg(32'h0100 + n * 4, 32'd0, $sformatf("V1[%0d] negative", n));
    end
    for (int l = 0; l < 12; l++) begin
      check_reg(32'h0200 + l * 4, 32'd0, $sformatf("V2[%0d] negative", l));
    end
  endtask

  // ---------------------------------------------------------------------
  // Phase 5: full state aperture.
  //
  // Every one of the 64 hidden and 12 output lanes is preloaded with a distinct
  // nonzero value through the MMIO aperture, then one identity-beta no-spike
  // step runs and all 76 lanes are read back. A decoder that aliases two
  // addresses, or a bench that only compares zeros with zeros, cannot pass.
  // ---------------------------------------------------------------------
  task automatic run_aperture_phase;
    int vals1 [0:63];
    int vals2 [0:11];

    write_reg(32'h0014, {16'd32768, 16'd0});           // beta 1.0, no spikes
    write_reg(32'h0018, {16'd32767, 16'd32767});       // nothing can fire
    for (int n = 0; n < 64; n++) begin
      vals1[n] = (n + 1) * 101 - 3000;
      write_reg(32'h0100 + n * 4, vals1[n]);
    end
    for (int l = 0; l < 12; l++) begin
      vals2[l] = 100 - (l + 1) * 53;
      write_reg(32'h0200 + l * 4, vals2[l]);
    end

    // Read back before the step as well, so a write that lands on the wrong
    // lane is caught independently of the step result.
    for (int n = 0; n < 64; n++) begin
      check_reg(32'h0100 + n * 4, vals1[n], $sformatf("V1[%0d] aperture write", n));
    end
    for (int l = 0; l < 12; l++) begin
      check_reg(32'h0200 + l * 4, vals2[l], $sformatf("V2[%0d] aperture write", l));
    end

    step_once("aperture");

    for (int n = 0; n < 64; n++) begin
      check_reg(32'h0100 + n * 4, vals1[n], $sformatf("V1[%0d] aperture hold", n));
    end
    for (int l = 0; l < 12; l++) begin
      check_reg(32'h0200 + l * 4, vals2[l], $sformatf("V2[%0d] aperture hold", l));
    end
    check_reg(32'h0030, 32'd0, "H_FIRED[31:0] aperture");
    check_reg(32'h0034, 32'd0, "H_FIRED[63:32] aperture");
    check_reg(32'h0020, 32'd0, "OUT_SPIKES aperture");
    for (int w = 0; w < 3; w++) begin
      check_reg(32'h0024 + w * 4, 32'd0, $sformatf("OUT_CNT aperture %0d", w));
    end
    if (dut.h_mask_q !== 64'd0) begin
      $display("FAIL id=%0d mode=%0d aperture h_mask_q=%h expected=0",
               ID, WEIGHTS_0213, dut.h_mask_q);
      $fatal(1);
    end
  endtask

  // ---------------------------------------------------------------------
  // Test sequence.
  // ---------------------------------------------------------------------
  initial begin
    wait (rst_ni == 1'b1);
    repeat (3) @(negedge clk);

    run_weight_phase();

    do_soft_reset();
    run_counter_phase();

    do_soft_reset();
    run_refill_phase();

    do_soft_reset();
    run_negative_phase();

    do_soft_reset();
    run_aperture_phase();

    $display("WEIGHTS_0213=%0d HARNESS PASS", WEIGHTS_0213);
    done = 1'b1;
  end
endmodule


module tb_weights;
  logic clk = 0;
  always #5 clk = ~clk;
  logic rst_base = 0;
  logic rst_n1, rst_n0;
  logic req1, req0;

  assign rst_n1 = rst_base && !req1;
  assign rst_n0 = rst_base && !req0;

  // The second instance also withholds one grant port per cycle, so the
  // ACCUM req_pending/rem_mask retry path is exercised.
  tb_weights_harness #(.WEIGHTS_0213(1'b1), .ID(1)) u_mode1 (
    .clk(clk), .rst_ni(rst_n1), .soft_rst_req(req1)
  );

  tb_weights_harness #(.WEIGHTS_0213(1'b0), .GRANT_STALL(1'b1), .ID(0)) u_mode0 (
    .clk(clk), .rst_ni(rst_n0), .soft_rst_req(req0)
  );

  initial begin
    rst_base = 1'b0;
    repeat (5) @(negedge clk);
    rst_base = 1'b1;
    wait (u_mode1.done && u_mode0.done);
    repeat (2) @(negedge clk);
    $display("INT32 WEIGHTS PASS");
    $finish;
  end
endmodule
