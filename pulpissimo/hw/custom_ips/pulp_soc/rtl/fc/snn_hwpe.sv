module snn_hwpe #(
  parameter bit WEIGHTS_0213 = 1'b0, // Integration can consume the existing SIMD weight layout.
  parameter int N_HID        = 64    // Hidden neuron count (multiple of 16, up to 128).
) (
  // 1. System Clock, Reset, and CPU Wake-up Interrupt
  input  logic        clk_i,
  input  logic        rst_ni,
  output logic        evt_o,

  // 2. 4-Port TCDM Master Interface (To/From L2 Memory Banks 0..3)
  output logic [3:0]        tcdm_req_o,
  input  logic [3:0]        tcdm_gnt_i,
  output logic [3:0][31:0]  tcdm_add_o,
  output logic [3:0]        tcdm_wen_o,
  output logic [3:0][3:0]   tcdm_be_o,
  output logic [3:0][31:0]  tcdm_wdata_o,
  input  logic [3:0]        tcdm_r_valid_i,
  input  logic [3:0][31:0]  tcdm_r_data_i,

  // 3. APB Peripheral Slave Interface (From/To CV32E40P CPU)
  input  logic        periph_req_i,
  output logic        periph_gnt_o,
  input  logic [31:0] periph_add_i,
  input  logic        periph_wen_i,   // Active-low: 0 = Write, 1 = Read
  input  logic [3:0]  periph_be_i,
  input  logic [31:0] periph_wdata_i,
  output logic [31:0] periph_r_data_o,
  output logic        periph_r_valid_o
);

  // =========================================================================
  // DERIVED GEOMETRY PARAMETERS
  // =========================================================================
  localparam int N_BEATS     = N_HID / 16;          // 4 for h64, 6 for h96
  localparam int BEAT_W      = $clog2(N_BEATS);     // 2 for h64, 3 for h96
  localparam int DECAY_CNT_W = $clog2(N_BEATS + 1); // 3 for h64 (0..4) and h96 (0..6)
  localparam int H_IDX_W     = $clog2(N_HID);       // 6 for h64, 7 for h96

  // =========================================================================
  // INTERNAL WIRES & REGISTERS CONNECTING THE 4 BLOCKS
  // =========================================================================

  // --- FSM States (Owned by Block 2, read by Blocks 1, 3, 4) ---
  typedef enum logic [2:0] {
    IDLE         = 3'd0,
    DECAY        = 3'd1,
    FETCH_SPIKES = 3'd2,
    ACCUM_L1     = 3'd3,
    FIRE_L1      = 3'd4,
    ACCUM_L2     = 3'd5,
    FIRE_L2      = 3'd6,
    DONE         = 3'd7
  } fsm_state_e;

  fsm_state_e state, nextstate;

  // --- Wires from Block 1 (APB Regs) -> To Blocks 2, 3, 4 ---
  logic        start_step;     // 1-cycle pulse: TRIGGER == 1
  logic        clear_state;    // 1-cycle pulse: TRIGGER == 2
  logic [31:0] spike_ptr_q;    // L2 address of spike_list[]
  logic [31:0] w1_ptr_q;       // L2 address of Layer-1 weights
  logic [31:0] w2_ptr_q;       // L2 address of Layer-2 weights
  logic [15:0] n_in_q;         // Number of input spikes this step
  logic [15:0] beta_scale_q;   // BETA_POW[N] decay multiplier (Q15)
  logic signed [15:0] th1_q;   // Layer-1 firing threshold
  logic signed [15:0] th2_q;   // Layer-2 firing threshold

  // --- Wires from Block 2 (FSM & Counters) -> To Blocks 3, 4 ---
  logic [DECAY_CNT_W-1:0] decay_cnt_q; // 0..N_BEATS counter for DECAY state
  logic [15:0]            spike_cnt_q; // 0..n_in_q-1 counter for ACCUM_L1
  logic [BEAT_W-1:0]      beat_q;      // 0..N_BEATS-1 counter for 16-neuron groups in ACCUM_L1
  logic [H_IDX_W-1:0]     h_idx_comb;  // 0..N_HID-1 index of next firing hidden neuron in ACCUM_L2

  // --- Wires from Block 3 (TCDM Fetcher) -> To Blocks 2, 4 ---
  logic                   all_requests_accepted;   // Current beat has received every required grant
  logic                   reads_in_flight;// Tells Block 2 if any granted read is still waiting for r_valid
  logic [3:0][BEAT_W-1:0] r_beat_q;       // Delayed beat_q (1 per port) for Block 4 when r_valid arrives
  logic [3:0]             r_is_l1_q;      // Marks returning read data as Layer-1 weights
  logic [3:0]             r_is_l2_q;      // Marks returning read data as Layer-2 weights
  logic [3:0]             read_needed_q;       // 1: this beat still needs a read accepted on this port
  logic [3:0]             response_expected_q; // 1: an accepted read has not returned its data yet
  logic [3:0]             r_is_spike_q;   // Identifies spike-list responses after grants
  logic [15:0]            spike_buf_q [0:7];
  logic [15:0]            cur_spike_idx;
  logic                   spike_reqs_accepted_q; // All spike requests accepted; responses may still be pending

  // --- Registers in Block 4 (Datapath) -> Read by Blocks 1, 2 ---
  logic signed [19:0] V1_q [0:N_HID-1];  // Hidden neuron flip-flops (with 4 guard bits)
  logic signed [19:0] V2_q [0:11];       // 12 Output neuron flip-flops (with 4 guard bits)
  logic signed [19:0] V1_d [0:N_HID-1];
  logic signed [19:0] V2_d [0:11];
  logic [N_HID-1:0]   h_mask_q;          // Hidden Spike Checklist
  logic [N_HID-1:0]   h_mask_d;          // Next hidden spike mask, to be driven by Block 4
  logic [N_HID-1:0]   h_fired_q;         // Last hidden firing result, retained for CPU checks.
  logic [10:0]        out_spikes_q;      // 11-bit Output Spike result for current step
  logic [10:0]        out_spikes_d;
  logic [10:0][7:0]   out_cnt_q;         // 11 saturating class spike counters
  logic [10:0][7:0]   out_cnt_d;

  // --- MMIO state-aperture decode helpers ---
  logic               v1_addr_hit, v2_addr_hit;
  logic [H_IDX_W-1:0] v1_word_idx;
  logic [3:0]         v2_word_idx;
  logic [127:0]       h_fired_padded;

  always_comb begin
    v1_word_idx = H_IDX_W'(periph_add_i[11:2] - 10'h040);
    v2_word_idx = periph_add_i[5:2];
    v1_addr_hit = (periph_add_i[1:0] == 2'b00)
                  && (periph_add_i[11:2] >= 10'h040)
                  && ({22'd0, periph_add_i[11:2]} < (32'h040 + 32'(N_HID)));
    // V2 aperture lives at 0x300..0x32C for all N_HID; keep 0x200..0x22C alias when N_HID <= 64.
    v2_addr_hit = (periph_add_i[1:0] == 2'b00)
                  && ((periph_add_i[11:8] == 4'h3)
                      || (N_HID <= 64 && periph_add_i[11:8] == 4'h2))
                  && (periph_add_i[7:2] < 6'd12);
    h_fired_padded = 128'd0;
    h_fired_padded[N_HID-1:0] = h_fired_q;
  end

assign periph_gnt_o = rst_ni && periph_req_i;
  // =========================================================================
  // BLOCK 1: APB REGISTER FILE (CPU <-> HWPE Configuration & Readback)
  // =========================================================================
  // - Decodes CPU writes to SPIKE_PTR, W1_PTR, W2_PTR, STEP_CFG, TH_CFG, TRIGGER
  // - Generates 1-cycle start_step and clear_state pulses
  // - Multiplexes STATUS, OUT_SPIKES, and OUT_CNT back to CPU on periph_r_data_o
  always_ff @(posedge clk_i or negedge rst_ni) begin : block1_apb_regs
    // [Block 1 Sequential Logic Goes Here]
    if (!rst_ni) begin
      spike_ptr_q      <= 32'd0;
      w1_ptr_q         <= 32'd0;
      w2_ptr_q         <= 32'd0;
      n_in_q           <= 16'd0;
      beta_scale_q     <= 16'd28672; // Default beta = 7/8 in Q15 (28672)
      th1_q            <= 16'sd1024;
      th2_q            <= 16'sd1024;
      start_step       <= 1'b0;
      clear_state      <= 1'b0;
      periph_r_valid_o <= 1'b0;
      periph_r_data_o  <= 32'd0;
    end else begin
      // Default: Command pulses and read-valid only stay high for 1 clock cycle
      start_step       <= 1'b0;
      clear_state      <= 1'b0;
      periph_r_valid_o <= 1'b0;

      // ---------------------------------------------------------------------
      // 1B. CPU WRITE PATH (periph_req_i == 1 AND periph_wen_i == 0)
      // ---------------------------------------------------------------------
      if (periph_req_i && !periph_wen_i) begin
        case (periph_add_i[11:0])
          12'h000: begin // 0x00: TRIGGER Register
            start_step  <= (periph_wdata_i == 32'd1); // Write 1 -> Start FSM
            clear_state <= (periph_wdata_i == 32'd2); // Write 2 -> Clear V1, V2, counts
          end
          12'h008: spike_ptr_q <= periph_wdata_i;       // 0x08: SPIKE_PTR
          12'h00C: w1_ptr_q    <= periph_wdata_i;       // 0x0C: W1_PTR
          12'h010: w2_ptr_q    <= periph_wdata_i;       // 0x10: W2_PTR
          12'h014: begin // 0x14: STEP_CFG
            n_in_q       <= periph_wdata_i[15:0];     // Lower 16b: number of input spikes
            beta_scale_q <= periph_wdata_i[31:16];    // Upper 16b: BETA_POW[N] (Q15)
          end
          12'h018: begin // 0x18: TH_CFG
            th1_q        <= signed'(periph_wdata_i[15:0]);  // Lower 16b: Layer-1 threshold
            th2_q        <= signed'(periph_wdata_i[31:16]); // Upper 16b: Layer-2 threshold
          end
          default: ;
        endcase
      end

      // ---------------------------------------------------------------------
      // 1C. CPU READ PATH (periph_req_i == 1 AND periph_wen_i == 1)
      // ---------------------------------------------------------------------
      if (periph_req_i && periph_wen_i) begin
        periph_r_valid_o <= 1'b1; // Tell CPU read data is valid next cycle
        if (v1_addr_hit) begin
          periph_r_data_o <= 32'(V1_q[v1_word_idx]);
        end else if (v2_addr_hit) begin
          periph_r_data_o <= 32'(V2_q[v2_word_idx]);
        end else begin
        case (periph_add_i[11:0])
          12'h004: periph_r_data_o <= {28'd0, state, ((state != IDLE) || start_step)}; // Include a just-accepted start.
          12'h008: periph_r_data_o <= spike_ptr_q;
          12'h00C: periph_r_data_o <= w1_ptr_q;
          12'h010: periph_r_data_o <= w2_ptr_q;
          12'h014: periph_r_data_o <= {beta_scale_q, n_in_q};
          12'h018: periph_r_data_o <= {th2_q, th1_q};
          12'h020: periph_r_data_o <= {21'd0, out_spikes_q};               // 0x20: OUT_SPIKES[10:0]
          12'h024: periph_r_data_o <= {out_cnt_q[3], out_cnt_q[2], out_cnt_q[1], out_cnt_q[0]};
          12'h028: periph_r_data_o <= {out_cnt_q[7], out_cnt_q[6], out_cnt_q[5], out_cnt_q[4]};
          12'h02C: periph_r_data_o <= {8'd0, out_cnt_q[10], out_cnt_q[9], out_cnt_q[8]};
          12'h030: periph_r_data_o <= h_fired_padded[31:0];
          12'h034: periph_r_data_o <= h_fired_padded[63:32];
          12'h038: periph_r_data_o <= h_fired_padded[95:64];
          12'h03C: periph_r_data_o <= h_fired_padded[127:96];
          default: periph_r_data_o <= 32'd0;
        endcase
        end
      end
    end
  end


  // =========================================================================
  // BLOCK 2: MAIN FSM & LOOP SEQUENCER (The Brain)
  // =========================================================================
  // - Steps state through: IDLE -> DECAY -> FETCH_SPIKES -> ACCUM_L1 -> FIRE_L1 -> ACCUM_L2 -> FIRE_L2 -> DONE
  // - Updates loop counters: decay_cnt_q (0..4), spike_cnt_q (0..n_in-1), beat_q (0..3)
  // - Finds lowest set bit (h_idx_comb) in h_mask_q during ACCUM_L2
  // - Pulses evt_o = 1 when state == DONE
  always_comb begin : block2_fsm_next_state
    // [Block 2 Combinational Next-State Logic Goes Here]
    nextstate = state; // Default: stay in the current state
    evt_o = 1'b0;
    h_idx_comb = '0;
    case (state)
      IDLE: begin
        if (start_step) begin
          nextstate = DECAY; // <-- Your answer from Question 1!
        end
      end

      DECAY: begin
        if (decay_cnt_q == DECAY_CNT_W'(N_BEATS)) begin
          if (n_in_q == 16'd0) begin
            nextstate =FIRE_L1 /* STATE A */; // If 0 input spikes, skip spike-fetch & L1 accum
          end else begin
            nextstate = FETCH_SPIKES/* STATE B */; // If >0 input spikes, go fetch the spikes!
          end
        end
      end
      FETCH_SPIKES: begin
        // Leave only after every granted spike read has returned and been buffered.
        if (spike_reqs_accepted_q && !reads_in_flight) begin
          nextstate = ACCUM_L1;
        end
      end
    ACCUM_L1: begin
        // When we finish the last beat (beat_q == N_BEATS - 1) of the current spike:
        if (beat_q == BEAT_W'(N_BEATS - 1) && all_requests_accepted) begin
          if (spike_cnt_q + 16'd1 == n_in_q) begin
            // Situation 1: That was the VERY LAST spike of the whole step!
            nextstate = FIRE_L1;
          end else if (spike_cnt_q[2:0] == 3'd7) begin
            // Situation 2: More spikes left, AND we just used slot 7 of spike_buf[0..7]!
            nextstate = FETCH_SPIKES;
          end else begin
            // Situation 3: More spikes left, AND the next spike is already in spike_buf!
            nextstate = ACCUM_L1;
          end
        end
      end
    FIRE_L1: begin
            if (!reads_in_flight) begin
            if (h_mask_d != '0) begin
                nextstate = ACCUM_L2;
            end else begin
                nextstate = FIRE_L2;
            end
            end
        end
    ACCUM_L2: begin
        for (int i = N_HID - 1; i >= 0; i--) begin
          if (h_mask_q[i]) begin
            h_idx_comb = i[H_IDX_W-1:0];
          end
        end
        if (all_requests_accepted && ((h_mask_q & (h_mask_q - {{(N_HID-1){1'b0}}, 1'b1})) == '0)) begin
          nextstate =FIRE_L2;
        end
      end
    FIRE_L2: begin
        if (!reads_in_flight) begin
          nextstate = DONE;
        end
      end
    DONE: begin
        nextstate = IDLE;
        evt_o = 1'b1;
      end
      // Next states (FETCH_SPIKES, ACCUM_L1, FIRE_L1, ACCUM_L2, FIRE_L2, DONE) go below...
      default: nextstate = IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin : block2_fsm_seq
    // [Block 2 State & Counter Flip-Flops Go Here]
    if (!rst_ni) begin
      state <= IDLE;
      decay_cnt_q <= '0;
      spike_cnt_q <= 16'd0;
      beat_q <= '0;
      spike_reqs_accepted_q <= 1'b0;
    end 
    else begin
      state <= nextstate; // Move to next state on clock edge
    if (state == IDLE && start_step) begin
        decay_cnt_q <= '0; // Start counter at 0 when entering DECAY
        spike_cnt_q <= 16'd0;
        beat_q <= '0;
        spike_reqs_accepted_q <= 1'b0;
      end 
    else if (state == DECAY) begin
        decay_cnt_q <= decay_cnt_q + DECAY_CNT_W'(1);
      end
    else if(state==FETCH_SPIKES) begin
        beat_q <= '0;
        if (spike_reqs_accepted_q && !reads_in_flight) begin
        spike_reqs_accepted_q <= 1'b0;
        end else if (!spike_reqs_accepted_q && all_requests_accepted) begin
        spike_reqs_accepted_q <= 1'b1; // Stop issuing spike reads until every response arrives
        end
    end
  else if (state == ACCUM_L1) begin
    if (all_requests_accepted) begin
      if (beat_q == BEAT_W'(N_BEATS - 1)) begin
        beat_q      <= '0;                  // Explicit wrap so non-power-of-two N_BEATS (e.g. 6) resets cleanly
        spike_cnt_q <= spike_cnt_q + 16'd1; // Finished all beats of this spike!
      end else begin
        beat_q <= beat_q + BEAT_W'(1);
      end
    end
  end
    end
    
    
end


  // =========================================================================
  // BLOCK 3: TCDM ADDRESS GENERATOR & PORT TRACKER (The Memory Fetcher)
  // =========================================================================
  // - Ties tcdm_wen_o = 4'b1111 (Read-Only)
  // - Computes tcdm_add_o[0..3] based on state (FETCH_SPIKES, ACCUM_L1, ACCUM_L2)
  // - read_needed_q clears on acceptance; response_expected_q clears when data returns
  // - Buffers 8 input spike indices in spike_buf_q[0..7]
  // - latches r_beat_q[0..3], r_is_l1_q[0..3], r_is_l2_q[0..3] on (req & gnt)
  assign cur_spike_idx  = spike_buf_q[spike_cnt_q[2:0]];
  assign reads_in_flight = |response_expected_q;

  always_comb begin : block3_tcdm_addr_comb
    // [Block 3 Combinational Address & Request Logic Goes Here]
    // Inside Block 3 (Combinational): driven directly by Block 2's `state`
    tcdm_wen_o   = 4'b1111; // Active-low writes: all accesses are reads
    tcdm_be_o    = '1;
    tcdm_wdata_o = '0;
    for (int p = 0; p < 4; p++) tcdm_add_o[p] = 32'd0;

    case (state)
      FETCH_SPIKES: begin
        if (!spike_reqs_accepted_q) begin
          for (int p = 0; p < 4; p++) begin
            tcdm_add_o[p] = spike_ptr_q + ({16'd0, spike_cnt_q} << 1) + (p * 4);
          end
        end
        // Once accepted, the request register is empty while responses fill the buffer.
      end

      ACCUM_L1: begin
        for (int p = 0; p < 4; p++) begin
          tcdm_add_o[p] = w1_ptr_q + ({16'd0, cur_spike_idx} * 32'(N_HID))
                                   + ({{(32-BEAT_W){1'b0}}, beat_q} << 4)
                                   + (p * 4);
        end
      end

      ACCUM_L2: begin
        for (int p = 0; p < 4; p++) begin
          tcdm_add_o[p] = w2_ptr_q + ({{(32-H_IDX_W){1'b0}}, h_idx_comb} * 32'd12) + (p * 4);
        end
      end

      // IDLE, DECAY, FIRE_L1, FIRE_L2, DONE: no memory requests
      default: ;
    endcase

    // A needed read stays requested until memory accepts it.
    tcdm_req_o = 4'b0000;
    for (int p = 0; p < 4; p++) begin
      if (read_needed_q[p]) begin
        if (!response_expected_q[p]) begin
          // No older read occupies this port.
          tcdm_req_o[p] = 1'b1;
        end else if (tcdm_r_valid_i[p]) begin
          // The OLDER read returns now, so this port can issue its next read.
          tcdm_req_o[p] = 1'b1;
        end
      end
    end

    // No reads needed means there is no beat to finish (for example, in IDLE).
    all_requests_accepted = 1'b0;
    if (read_needed_q != 4'b0000) begin
      all_requests_accepted = 1'b1;
      for (int p = 0; p < 4; p++) begin
        if (read_needed_q[p]) begin
          // Every needed read must be presented AND granted at this edge.
          if (!tcdm_req_o[p]) all_requests_accepted = 1'b0;
          if (!tcdm_gnt_i[p]) all_requests_accepted = 1'b0;
        end
      end
    end
  end


  always_ff @(posedge clk_i or negedge rst_ni) begin : block3_tcdm_tracker_seq
    if (!rst_ni) begin
      read_needed_q <= 4'b0000;
      response_expected_q <= 4'b0000;
      r_beat_q       <= '0;
      r_is_spike_q   <= 4'b0000;
      r_is_l1_q      <= 4'b0000;
      r_is_l2_q      <= 4'b0000;
      for (int i = 0; i < 8; i++) begin
        spike_buf_q[i] <= 16'd0;
      end
    end else begin
      // Start with only the requests used by the state we are entering.
      // This loads the beat on the same edge as the FSM transition: no setup cycle.
      if (state != nextstate) begin
        case (nextstate)
          FETCH_SPIKES: read_needed_q <= 4'b1111; // Eight indices
          ACCUM_L1:     read_needed_q <= 4'b1111; // Sixteen weights
          ACCUM_L2:     read_needed_q <= 4'b0111; // Twelve weights
          default:      read_needed_q <= 4'b0000;
        endcase
      end else if (all_requests_accepted) begin
        // Accumulation may start another beat without changing FSM state.
        // Spike fetching instead stops requesting until its responses arrive.
        case (state)
          ACCUM_L1: read_needed_q <= 4'b1111;
          ACCUM_L2: read_needed_q <= 4'b0111;
          default:  read_needed_q <= 4'b0000;
        endcase
      end else begin
        // Remember acceptance directly: no intermediate remaining-request mask.
        for (int p = 0; p < 4; p++) begin
          if (tcdm_req_o[p] && tcdm_gnt_i[p]) begin
            read_needed_q[p] <= 1'b0;
          end
        end
      end

      for (int p = 0; p < 4; p++) begin
        // Use the tags saved at grant time, even if the FSM has changed state.
        if (tcdm_r_valid_i[p] && response_expected_q[p]) begin
          response_expected_q[p] <= 1'b0;
          r_is_spike_q[p]   <= 1'b0;
          r_is_l1_q[p]      <= 1'b0;
          r_is_l2_q[p]      <= 1'b0;
          if (r_is_spike_q[p]) begin
            // Each 32-bit word contains two consecutive 16-bit indices.
            spike_buf_q[2*p]   <= tcdm_r_data_i[p][15:0];
            spike_buf_q[2*p+1] <= tcdm_r_data_i[p][31:16];
          end
        end

        // A simultaneous new grant replaces the consumed read's tracking.
        // The interface is assumed to return each read at least one cycle later.
        if (tcdm_req_o[p] && tcdm_gnt_i[p]) begin
          response_expected_q[p] <= 1'b1;
          r_beat_q[p]       <= beat_q;
          r_is_spike_q[p]   <= (state == FETCH_SPIKES);
          r_is_l1_q[p]      <= (state == ACCUM_L1);
          r_is_l2_q[p]      <= (state == ACCUM_L2);
        end
      end
    end
  end


  // =========================================================================
  // BLOCK 4: 16-LANE NEURON DATAPATH & STATE FLIP-FLOPS (The Muscle)
  // =========================================================================
  // - 16 parallel math lanes (5-to-1 MUX + Q15 Decay Multiplier + Weight Adder)
  // - Updates V1_q[0..63] and V2_q[0..11] on DECAY, ACCUM_L1 (via r_beat_q), ACCUM_L2
  // - Clamps V1_q/V2_q to int16, checks V > TH, resets V -= TH, and updates h_mask_q / out_spikes_q
  always_comb begin : block4_datapath_lanes_comb
    // [Block 4 Combinational 16-Lane Math Goes Here]
        h_mask_d = h_mask_q;
        out_spikes_d = out_spikes_q;
        out_cnt_d = out_cnt_q;
        for (int i = 0; i < N_HID; i++) begin
            V1_d[i] = V1_q[i];
        end

        for (int i = 0; i < 12; i++) begin
            V2_d[i] = V2_q[i];
        end
    case(state)
    DECAY: begin
        if (decay_cnt_q != DECAY_CNT_W'(N_BEATS)) begin
            for (int lane = 0; lane < 16; lane++) begin
                if ((int'(decay_cnt_q)*16 + lane) < N_HID) begin
                    V1_d[int'(decay_cnt_q)*16 + lane] =
                        20'((37'(V1_q[int'(decay_cnt_q)*16 + lane])
                             * $signed({1'b0, beta_scale_q}) + 37'sd16384) >>> 15);
                end
            end
        end
        else begin
            for (int lane = 0; lane < 12; lane++) begin
               V2_d[lane] =
                   20'((37'(V2_q[lane]) * $signed({1'b0, beta_scale_q}) + 37'sd16384) >>> 15);
            end
        end
    end
    FIRE_L1: begin
        if(!reads_in_flight) begin
            // Build a fresh spike mask after every weight has been added.
            h_mask_d = '0;
            for (int i = 0; i < N_HID; i++) begin
                // Clamp to the signed 16-bit range before checking the threshold.
                if (V1_d[i] > 20'sd32767) begin
                    V1_d[i] = 20'sd32767;
                end else if (V1_d[i] < -20'sd32768) begin
                    V1_d[i] = -20'sd32768;
                end

                if (V1_d[i] > 20'(th1_q)) begin
                    h_mask_d[i] = 1'b1;
                    V1_d[i] = V1_d[i] - 20'(th1_q);
                end
            end
        end
    end
    ACCUM_L2: begin
        if (all_requests_accepted) begin
            // Remove the lowest set bit after all requests for this neuron are accepted.
            h_mask_d = h_mask_q & (h_mask_q - {{(N_HID-1){1'b0}}, 1'b1});
        end
    end
    FIRE_L2: begin
        if (!reads_in_flight) begin
            out_spikes_d = 11'd0;
            // Only entries 0..10 are real output classes; entry 11 is padding.
            for (int i = 0; i < 11; i++) begin
                if (V2_d[i] > 20'sd32767) begin
                    V2_d[i] = 20'sd32767;
                end else if (V2_d[i] < -20'sd32768) begin
                    V2_d[i] = -20'sd32768;
                end

                if (V2_d[i] > 20'(th2_q)) begin
                    out_spikes_d[i] = 1'b1;
                    V2_d[i] = V2_d[i] - 20'(th2_q);
                    if (out_cnt_q[i] != 8'hFF) begin
                        out_cnt_d[i] = out_cnt_q[i] + 8'd1;
                    end
                end
            end
        end
    end




    endcase

    // Each returning port supplies four signed weights for four neurons.
    // Responses can arrive after the FSM leaves ACCUM_L1.
    for (int p = 0; p < 4; p++) begin
        if (tcdm_r_valid_i[p] && response_expected_q[p] && r_is_l1_q[p]
            && int'(r_beat_q[p]) < N_BEATS) begin
            for (int b = 0; b < 4; b++) begin
                case (b)
                    0: V1_d[int'(r_beat_q[p])*16 + p*4 + b] =
                           V1_d[int'(r_beat_q[p])*16 + p*4 + b]
                           + $signed(tcdm_r_data_i[p][7:0]);
                    1: V1_d[int'(r_beat_q[p])*16 + p*4 + b] =
                           V1_d[int'(r_beat_q[p])*16 + p*4 + b]
                           + (WEIGHTS_0213 ? $signed(tcdm_r_data_i[p][23:16]) : $signed(tcdm_r_data_i[p][15:8]));
                    2: V1_d[int'(r_beat_q[p])*16 + p*4 + b] =
                           V1_d[int'(r_beat_q[p])*16 + p*4 + b]
                           + (WEIGHTS_0213 ? $signed(tcdm_r_data_i[p][15:8]) : $signed(tcdm_r_data_i[p][23:16]));
                    3: V1_d[int'(r_beat_q[p])*16 + p*4 + b] =
                           V1_d[int'(r_beat_q[p])*16 + p*4 + b]
                           + $signed(tcdm_r_data_i[p][31:24]);
                endcase
            end
        end
    end

    // Layer-2 responses use ports 0..2 and have no beat offset.
    for (int p = 0; p < 3; p++) begin
        if (tcdm_r_valid_i[p] && response_expected_q[p] && r_is_l2_q[p]) begin
            for (int b = 0; b < 4; b++) begin
                case (b)
                    0: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + $signed(tcdm_r_data_i[p][7:0]);
                    1: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + (WEIGHTS_0213 ? $signed(tcdm_r_data_i[p][23:16]) : $signed(tcdm_r_data_i[p][15:8]));
                    2: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + (WEIGHTS_0213 ? $signed(tcdm_r_data_i[p][15:8]) : $signed(tcdm_r_data_i[p][23:16]));
                    3: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + $signed(tcdm_r_data_i[p][31:24]);
                endcase
            end
        end
    end

  end

  always_ff @(posedge clk_i or negedge rst_ni) begin : block4_neuron_state_seq
    // [Block 4 V1_q, V2_q, h_mask_q, out_spikes_q Flip-Flops Go Here]
    if(!rst_ni) begin
        h_mask_q <= '0;
        h_fired_q <= '0;
        out_spikes_q <= 11'd0;
        out_cnt_q <= '0;
        for (int i = 0; i < N_HID; i++) begin
            V1_q[i] <= '0;
        end
        for (int i = 0; i < 12; i++) begin
            V2_q[i] <= '0;
        end
    end
    // A clear is honoured only while idle. A clear issued during a step would
    // wipe the in-flight V1/V2 state before the result is committed.
    else if(clear_state && state == IDLE) begin
        h_mask_q <= '0;
        h_fired_q <= '0;
        out_spikes_q <= 11'd0;
        out_cnt_q <= '0;
        for (int i = 0; i < N_HID; i++) begin
            V1_q[i] <= '0;
        end
        for (int i = 0; i < 12; i++) begin
            V2_q[i] <= '0;
        end
    end
    else begin
        h_mask_q <= h_mask_d;
        if (state == FIRE_L1 && !reads_in_flight) h_fired_q <= h_mask_d;
        out_spikes_q <= out_spikes_d;
        out_cnt_q <= out_cnt_d;
        for (int i = 0; i < N_HID; i++) begin
            V1_q[i] <= V1_d[i];
        end

        for (int i = 0; i < 12; i++) begin
            V2_q[i] <= V2_d[i];
        end
        // State aperture for context initialization and untimed verification.
        // Real inference keeps these registers inside the engine between steps.
        if (state == IDLE && !start_step && periph_req_i && !periph_wen_i) begin
            if (v1_addr_hit)
                V1_q[v1_word_idx] <= 20'(periph_wdata_i);
            else if (v2_addr_hit)
                V2_q[v2_word_idx] <= 20'(periph_wdata_i);
        end
    end
  end

endmodule
