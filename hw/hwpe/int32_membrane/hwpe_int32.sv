module snn_hwpe #(
  parameter bit WEIGHTS_0213 = 1'b0 // Integration can consume the existing SIMD weight layout.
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
  logic [15:0] beta_scale_q;   // BETA_POW[N] in Q15, shifted into Q31 for decay
  logic signed [15:0] th1_q;   // Layer-1 firing threshold
  logic signed [15:0] th2_q;   // Layer-2 firing threshold

  // --- Wires from Block 2 (FSM & Counters) -> To Blocks 3, 4 ---
  logic [2:0]  decay_cnt_q;    // 0..4 counter for DECAY state
  logic [15:0] spike_cnt_q;    // 0..n_in_q-1 counter for ACCUM_L1
  logic [1:0]  beat_q;         // 0..3 counter for 16-neuron groups in ACCUM_L1
  logic [5:0]  h_idx_comb;     // 0..63 index of next firing hidden neuron in ACCUM_L2

  // --- Wires from Block 3 (TCDM Fetcher) -> To Blocks 2, 4 ---
  logic        beat_granted;   // Tells Block 2 all requested ports got tcdm_gnt_i
  logic        reads_in_flight;// Tells Block 2 if any granted read is still waiting for r_valid
  logic [3:0][1:0] r_beat_q;   // Delayed beat_q (1 per port) for Block 4 when r_valid arrives
  logic [3:0]      r_is_l1_q;  // Marks returning read data as Layer-1 weights
  logic [3:0]      r_is_l2_q;  // Marks returning read data as Layer-2 weights
  logic [3:0]      active_ports, req_pending_q, rem_mask;
  logic [3:0]      read_pending_q; // At most one outstanding read per port
  logic [3:0]      r_is_spike_q;   // Identifies spike-list responses after grants
  logic [15:0]     spike_buf_q [0:7];
  logic [15:0]     cur_spike_idx;
  logic            fetch_wait_r_q; // All spike requests granted; wait for responses

  // --- Registers in Block 4 (Datapath) -> Read by Blocks 1, 2 ---
  logic signed [31:0] V1_q [0:63];       // 64 Hidden neuron voltages, signed 32-bit
  logic signed [31:0] V2_q [0:11];       // 12 Output neuron voltages, signed 32-bit
  logic signed [35:0] V1_d [0:63];       // Wide next-state so a step cannot wrap
  logic signed [35:0] V2_d [0:11];
  logic signed [35:0] V1_acc_q [0:63];   // Wide working accumulator for one step
  logic signed [35:0] V2_acc_q [0:11];
  logic [63:0]        h_mask_q;          // 64-bit Hidden Spike Checklist
  logic [63:0]        h_mask_d;          // Next hidden spike mask, to be driven by Block 4
  logic [63:0]        h_fired_q;         // Last hidden firing result, retained for CPU checks.
  logic [10:0]        out_spikes_q;      // 11-bit Output Spike result for current step
  logic [10:0]        out_spikes_d;
  logic [10:0][7:0]   out_cnt_q;         // 1 saturating class spike counters
  logic [10:0][7:0]   out_cnt_d;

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
          6'h00: begin // 0x00: TRIGGER Register
            start_step  <= (periph_wdata_i == 32'd1); // Write 1 -> Start FSM
            clear_state <= (periph_wdata_i == 32'd2); // Write 2 -> Clear V1, V2, counts
          end
          6'h08: spike_ptr_q <= periph_wdata_i;       // 0x08: SPIKE_PTR
          6'h0C: w1_ptr_q    <= periph_wdata_i;       // 0x0C: W1_PTR
          6'h10: w2_ptr_q    <= periph_wdata_i;       // 0x10: W2_PTR
          6'h14: begin // 0x14: STEP_CFG
            n_in_q       <= periph_wdata_i[15:0];     // Lower 16b: number of input spikes
            beta_scale_q <= periph_wdata_i[31:16];    // Upper 16b: BETA_POW[N] (Q15)
          end
          6'h18: begin // 0x18: TH_CFG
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
        if (periph_add_i[11:8] == 4'h1 && periph_add_i[1:0] == 2'b00) begin
          periph_r_data_o <= V1_q[periph_add_i[7:2]];
        end else if (periph_add_i[11:8] == 4'h2 && periph_add_i[7:2] < 6'd12
                     && periph_add_i[1:0] == 2'b00) begin
          periph_r_data_o <= V2_q[periph_add_i[7:2]];
        end else begin
        case (periph_add_i[11:0])
          6'h04: periph_r_data_o <= {28'd0, state, ((state != IDLE) || start_step)}; // Include a just-accepted start.
          6'h08: periph_r_data_o <= spike_ptr_q;
          6'h0C: periph_r_data_o <= w1_ptr_q;
          6'h10: periph_r_data_o <= w2_ptr_q;
          6'h14: periph_r_data_o <= {beta_scale_q, n_in_q};
          6'h18: periph_r_data_o <= {th2_q, th1_q};
          6'h20: periph_r_data_o <= {21'd0, out_spikes_q};               // 0x20: OUT_SPIKES[10:0]
          6'h24: periph_r_data_o <= {out_cnt_q[3], out_cnt_q[2], out_cnt_q[1], out_cnt_q[0]};
          6'h28: periph_r_data_o <= {out_cnt_q[7], out_cnt_q[6], out_cnt_q[5], out_cnt_q[4]};
          6'h2C: periph_r_data_o <= {8'd0, out_cnt_q[10], out_cnt_q[9], out_cnt_q[8]};
          6'h30: periph_r_data_o <= h_fired_q[31:0];
          6'h34: periph_r_data_o <= h_fired_q[63:32];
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
    h_idx_comb = 6'd0;
    case (state)
      IDLE: begin
        if (start_step) begin
          nextstate = DECAY; // <-- Your answer from Question 1!
        end
      end

      DECAY: begin
        if (decay_cnt_q == 3'd4) begin
          if (n_in_q == 16'd0) begin
            nextstate =FIRE_L1 /* STATE A */; // If 0 input spikes, skip spike-fetch & L1 accum
          end else begin
            nextstate = FETCH_SPIKES/* STATE B */; // If >0 input spikes, go fetch the spikes!
          end
        end
      end
      FETCH_SPIKES: begin
        // Leave only after every granted spike read has returned and been buffered.
        if (fetch_wait_r_q && !reads_in_flight) begin
          nextstate = ACCUM_L1;
        end
      end
    ACCUM_L1: begin
        // When we finish the 4th beat (beat_q == 3) of the current spike:
        if (beat_q == 2'd3 && beat_granted) begin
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
            if (h_mask_d != 64'd0) begin
                nextstate = ACCUM_L2;
            end else begin
                nextstate = FIRE_L2;
            end
            end
        end
    ACCUM_L2: begin
        for (int i = 63; i >= 0; i--) begin
          if (h_mask_q[i]) begin
            h_idx_comb = i[5:0];
          end
        end
            if (beat_granted && ((h_mask_q & (h_mask_q - 64'd1)) == 64'd0)) begin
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
      decay_cnt_q <= 3'd0;
      spike_cnt_q<=3'd0;
      beat_q<=3'd0;
      fetch_wait_r_q <= 1'b0;
    end 
    else begin
      state <= nextstate; // Move to next state on clock edge
    if (state == IDLE && start_step) begin
        decay_cnt_q <= 3'd0; // Start counter at 0 when entering DECAY
        spike_cnt_q<=3'd0;
        beat_q<=3'd0;
        fetch_wait_r_q <= 1'b0;
      end 
    else if (state == DECAY) begin
        decay_cnt_q <= decay_cnt_q+1;
      end
    else if(state==FETCH_SPIKES) begin
        beat_q <= 2'd0;
        if (fetch_wait_r_q && !reads_in_flight) begin
        fetch_wait_r_q <= 1'b0;
        end else if (!fetch_wait_r_q && beat_granted) begin
        fetch_wait_r_q <= 1'b1; // Stop issuing spike reads until every response arrives
        end
    end
  else if (state == ACCUM_L1) begin
    if (beat_granted) begin
      beat_q <= beat_q + 2'd1; // <-- HERE is where beat_q counts 0 -> 1 -> 2 -> 3!
      if (beat_q == 2'd3) begin
        spike_cnt_q <= spike_cnt_q + 16'd1; // Finished all 4 beats of this spike!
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
  // - Tracks per-port grants using req_pending_q[3:0] -> outputs beat_granted to Block 2
  // - Buffers 8 input spike indices in spike_buf_q[0..7]
  // - latches r_beat_q[0..3], r_is_l1_q[0..3], r_is_l2_q[0..3] on (req & gnt)
  assign cur_spike_idx  = spike_buf_q[spike_cnt_q[2:0]];
  assign reads_in_flight = |read_pending_q;

  always_comb begin : block3_tcdm_addr_comb
    // [Block 3 Combinational Address & Request Logic Goes Here]
    // Inside Block 3 (Combinational): driven directly by Block 2's `state`
    active_ports = 4'b0000;
    tcdm_wen_o   = 4'b1111; // Active-low writes: all accesses are reads
    tcdm_be_o    = '1;
    tcdm_wdata_o = '0;
    for (int p = 0; p < 4; p++) tcdm_add_o[p] = 32'd0;

    case (state)
      FETCH_SPIKES: begin
        if (!fetch_wait_r_q) begin
          active_ports = 4'b1111; // Ask all 4 ports for 8 spike indices
          for (int p = 0; p < 4; p++) begin
            tcdm_add_o[p] = spike_ptr_q + ({16'd0, spike_cnt_q} << 1) + (p * 4);
          end
        end
        // When fetch_wait_r_q == 1, active_ports stays 4'b0000 (stop asking, wait for data)
      end

      ACCUM_L1: begin
        active_ports = 4'b1111; // Ask all 4 ports for 16 Layer-1 weights
        for (int p = 0; p < 4; p++) begin
          tcdm_add_o[p] = w1_ptr_q + ({16'd0, cur_spike_idx} << 6)
                                   + ({26'd0, beat_q} << 4)
                                   + (p * 4);
        end
      end

      ACCUM_L2: begin
        active_ports = 4'b0111; // Ask only Ports 0..2 for 12 Layer-2 weights
        for (int p = 0; p < 4; p++) begin
          tcdm_add_o[p] = w2_ptr_q + ({26'd0, h_idx_comb} * 32'd12) + (p * 4);
        end
      end

      // IDLE, DECAY, FIRE_L1, FIRE_L2, DONE: no memory requests
      default: begin
        active_ports = 4'b0000;
      end
    endcase

    // Combine with req_pending_q to produce requests, remaining mask, and beat_granted:
    // Preserve a port's response tags until its old read returns. A new read
    // may be accepted on the same edge that consumes the previous response.
    tcdm_req_o   = active_ports & req_pending_q
                  & (~read_pending_q | tcdm_r_valid_i);
    rem_mask     = (active_ports & req_pending_q)
                  & ~(tcdm_req_o & tcdm_gnt_i);
    beat_granted = (active_ports != 4'b0000) && (rem_mask == 4'b0000);
  end


  always_ff @(posedge clk_i or negedge rst_ni) begin : block3_tcdm_tracker_seq
    if (!rst_ni) begin
      req_pending_q  <= 4'b1111;
      read_pending_q <= 4'b0000;
      r_beat_q       <= '0;
      r_is_spike_q   <= 4'b0000;
      r_is_l1_q      <= 4'b0000;
      r_is_l2_q      <= 4'b0000;
      for (int i = 0; i < 8; i++) begin
        spike_buf_q[i] <= 16'd0;
      end
    end else begin
      // Rearm all ports for the next beat, or remember only ungranted ports.
      if (active_ports == 4'b0000 || beat_granted) begin
        req_pending_q <= 4'b1111;
      end else begin
        req_pending_q <= rem_mask;
      end

      for (int p = 0; p < 4; p++) begin
        // Use the tags saved at grant time, even if the FSM has changed state.
        if (tcdm_r_valid_i[p] && read_pending_q[p]) begin
          read_pending_q[p] <= 1'b0;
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
          read_pending_q[p] <= 1'b1;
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
  // - 16 parallel math lanes (weight adder + Q31 decay multiplier)
  // - Fills wide accumulators on DECAY, then adds weights in ACCUM_L1 and ACCUM_L2
  // - Clamps the wide value to int32 at FIRE, checks V > TH, resets V -= TH
  // - Commits the 32-bit V1_q and V2_q once per step and updates h_mask_q / out_spikes_q
  function automatic logic signed [35:0] weight36(input logic [7:0] byte_in);
    weight36 = 36'($signed(byte_in)); // Sign-extend a packed int8 weight into the wide lane
  endfunction

  function automatic logic signed [31:0] clip32(input logic signed [35:0] wide_in);
    if (wide_in > 36'sd2147483647)
      clip32 = 32'sd2147483647;
    else if (wide_in < -36'sd2147483648)
      clip32 = 32'sh80000000;
    else
      clip32 = wide_in[31:0];
  endfunction

  always_comb begin : block4_datapath_lanes_comb
    // [Block 4 Combinational 16-Lane Math Goes Here]
        h_mask_d = h_mask_q;
        out_spikes_d = out_spikes_q;
        out_cnt_d = out_cnt_q;
        for (int i = 0; i < 64; i++) begin
            V1_d[i] = V1_acc_q[i];
        end

        for (int i = 0; i < 12; i++) begin
            V2_d[i] = V2_acc_q[i];
        end
    case(state)
    DECAY: begin
        if(decay_cnt_q!=4) begin
            for (int lane = 0; lane < 16; lane++) begin
               V1_d[decay_cnt_q*16 + lane] =
                   36'((64'(V1_q[decay_cnt_q*16 + lane])
                        * $signed({1'b0, beta_scale_q, 16'b0}) + 64'sd1073741824) >>> 31);
            end
        end
        else begin
            for (int lane = 0; lane < 12; lane++) begin
               V2_d[lane] =
                   36'((64'(V2_q[lane])
                        * $signed({1'b0, beta_scale_q, 16'b0}) + 64'sd1073741824) >>> 31);
            end
        end
    end
    FIRE_L1: begin
        if(!reads_in_flight) begin
            // Build a fresh spike mask after every weight has been added.
            h_mask_d = 64'd0;
            for (int i = 0; i < 64; i++) begin
                // Clamp the wide next-state to the signed 32-bit range before checking the threshold.
                if (V1_d[i] > 36'sd2147483647) begin
                    V1_d[i] = 36'sd2147483647;
                end else if (V1_d[i] < -36'sd2147483648) begin
                    V1_d[i] = -36'sd2147483648;
                end

                if (V1_d[i] > $signed(36'(th1_q))) begin
                    h_mask_d[i] = 1'b1;
                    V1_d[i] = V1_d[i] - $signed(36'(th1_q));
                end
            end
        end
    end
    ACCUM_L2: begin
        if (beat_granted) begin
            // Remove the lowest set bit after all requests for this neuron are accepted.
            h_mask_d = h_mask_q & (h_mask_q - 64'd1);
        end
    end
    FIRE_L2: begin
        if (!reads_in_flight) begin
            out_spikes_d = 11'd0;
            // Only entries 0..10 are real output classes; entry 11 is padding.
            for (int i = 0; i < 11; i++) begin
                if (V2_d[i] > 36'sd2147483647) begin
                    V2_d[i] = 36'sd2147483647;
                end else if (V2_d[i] < -36'sd2147483648) begin
                    V2_d[i] = -36'sd2147483648;
                end

                if (V2_d[i] > $signed(36'(th2_q))) begin
                    out_spikes_d[i] = 1'b1;
                    V2_d[i] = V2_d[i] - $signed(36'(th2_q));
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
        if (tcdm_r_valid_i[p] && read_pending_q[p] && r_is_l1_q[p]) begin
            for (int b = 0; b < 4; b++) begin
                case (b)
                    0: V1_d[r_beat_q[p]*16 + p*4 + b] =
                           V1_d[r_beat_q[p]*16 + p*4 + b]
                           + weight36(tcdm_r_data_i[p][7:0]);
                    1: V1_d[r_beat_q[p]*16 + p*4 + b] =
                           V1_d[r_beat_q[p]*16 + p*4 + b]
                           + (WEIGHTS_0213 ? weight36(tcdm_r_data_i[p][23:16]) : weight36(tcdm_r_data_i[p][15:8]));
                    2: V1_d[r_beat_q[p]*16 + p*4 + b] =
                           V1_d[r_beat_q[p]*16 + p*4 + b]
                           + (WEIGHTS_0213 ? weight36(tcdm_r_data_i[p][15:8]) : weight36(tcdm_r_data_i[p][23:16]));
                    3: V1_d[r_beat_q[p]*16 + p*4 + b] =
                           V1_d[r_beat_q[p]*16 + p*4 + b]
                           + weight36(tcdm_r_data_i[p][31:24]);
                endcase
            end
        end
    end

    // Layer-2 responses use ports 0..2 and have no beat offset.
    for (int p = 0; p < 3; p++) begin
        if (tcdm_r_valid_i[p] && read_pending_q[p] && r_is_l2_q[p]) begin
            for (int b = 0; b < 4; b++) begin
                case (b)
                    0: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + weight36(tcdm_r_data_i[p][7:0]);
                    1: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + (WEIGHTS_0213 ? weight36(tcdm_r_data_i[p][23:16]) : weight36(tcdm_r_data_i[p][15:8]));
                    2: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + (WEIGHTS_0213 ? weight36(tcdm_r_data_i[p][15:8]) : weight36(tcdm_r_data_i[p][23:16]));
                    3: V2_d[p*4 + b] = V2_d[p*4 + b]
                                      + weight36(tcdm_r_data_i[p][31:24]);
                endcase
            end
        end
    end

  end

  always_ff @(posedge clk_i or negedge rst_ni) begin : block4_neuron_state_seq
    // [Block 4 V1_q, V2_q, h_mask_q, out_spikes_q Flip-Flops Go Here]
    if(!rst_ni) begin
        h_mask_q <= 64'd0;
        h_fired_q <= 64'd0;
        out_spikes_q <= 11'd0;
        out_cnt_q <= '0;
        for (int i = 0; i < 64; i++) begin
            V1_q[i] <= 0;
            V1_acc_q[i] <= 0;
        end
        for (int i = 0; i < 12; i++) begin
            V2_q[i] <=0;
            V2_acc_q[i] <= 0;
        end
    end
    // A clear is only honoured while the engine is idle. A clear issued in the
    // middle of a step is ignored, so it cannot wipe V1_acc_q/V2_acc_q while
    // weight data is still landing and corrupt the in-flight result.
    else if(clear_state && state == IDLE) begin
        h_mask_q <= 64'd0;
        h_fired_q <= 64'd0;
        out_spikes_q <= 11'd0;
        out_cnt_q <= '0;
        for (int i = 0; i < 64; i++) begin
            V1_q[i] <= '0;
            V1_acc_q[i] <= '0;
        end
        for (int i = 0; i < 12; i++) begin
            V2_q[i] <= '0;
            V2_acc_q[i] <= '0;
        end
    end
    else begin
        h_mask_q <= h_mask_d;
        if (state == FIRE_L1 && !reads_in_flight) h_fired_q <= h_mask_d;
        out_spikes_q <= out_spikes_d;
        out_cnt_q <= out_cnt_d;
        // V1_acc_q and V2_acc_q hold one step in 36 bits. They follow the
        // next-state every cycle so a weight that returns after ACCUM still
        // lands. The named 32-bit state is written once per step from the
        // clamped and threshold-subtracted value.
        if (state == IDLE) begin
            for (int i = 0; i < 64; i++) V1_acc_q[i] <= 36'(V1_q[i]);
            for (int i = 0; i < 12; i++) V2_acc_q[i] <= 36'(V2_q[i]);
        end else begin
            for (int i = 0; i < 64; i++) V1_acc_q[i] <= V1_d[i];
            for (int i = 0; i < 12; i++) V2_acc_q[i] <= V2_d[i];
        end
        if (state == FIRE_L1 && !reads_in_flight) begin
            for (int i = 0; i < 64; i++) V1_q[i] <= clip32(V1_d[i]);
        end else if (state == FIRE_L2 && !reads_in_flight) begin
            for (int i = 0; i < 12; i++) V2_q[i] <= clip32(V2_d[i]);
        end

        // State aperture for context initialization and untimed verification.
        // Real inference keeps these registers inside the engine between steps.
        if (state == IDLE && !start_step && periph_req_i && !periph_wen_i
            && periph_add_i[1:0] == 2'b00) begin
            if (periph_add_i[11:8] == 4'h1)
                V1_q[periph_add_i[7:2]] <= periph_wdata_i;
            else if (periph_add_i[11:8] == 4'h2 && periph_add_i[7:2] < 6'd12)
                V2_q[periph_add_i[7:2]] <= periph_wdata_i;
        end
    end
  end

endmodule
