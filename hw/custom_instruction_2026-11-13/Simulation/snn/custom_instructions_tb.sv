// Focused decoder-to-ALU checks; full pipeline coverage comes from run_tests.py.
`timescale 1ns/1ps
module custom_instructions_tb;
  import cv32e40p_pkg::*;
  logic clk = 0;
  always #5 clk = ~clk;
  logic [31:0] instruction = 0;
  logic [31:0] voltages = 0, weights = 0, result;
  logic deassert_we = 0;
  logic illegal, disabled_illegal, alu_enable, write_enable, mem_write_enable;
  logic rega_used, regb_used, regc_used, data_request, data_write;
  logic [2:0] operand_a_select, operand_b_select;
  logic [1:0] branch_control;
  logic [1:0] vector_mode;
  alu_opcode_e operation;
  int checks = 0;

  cv32e40p_decoder #(.COREV_PULP(1)) decoder (
    .instr_rdata_i(instruction), .deassert_we_i(deassert_we),
    .illegal_c_insn_i(1'b0), .fs_off_i(1'b1), .frm_i(3'b0),
    .current_priv_lvl_i(PRIV_LVL_M), .debug_mode_i(1'b0),
    .debug_wfi_no_sleep_i(1'b0), .mcounteren_i(32'b0),
    .illegal_insn_o(illegal), .alu_operator_o(operation), .alu_en_o(alu_enable),
    .regfile_alu_we_o(write_enable), .regfile_mem_we_o(mem_write_enable),
    .rega_used_o(rega_used), .regb_used_o(regb_used), .regc_used_o(regc_used),
    .alu_op_a_mux_sel_o(operand_a_select), .alu_op_b_mux_sel_o(operand_b_select),
    .alu_vec_mode_o(vector_mode),
    .data_req_o(data_request), .data_we_o(data_write),
    .ctrl_transfer_insn_in_id_o(branch_control)
  );

  cv32e40p_decoder #(.COREV_PULP(0)) disabled_decoder (
    .instr_rdata_i(instruction), .deassert_we_i(deassert_we),
    .illegal_c_insn_i(1'b0), .fs_off_i(1'b1), .frm_i(3'b0),
    .current_priv_lvl_i(PRIV_LVL_M), .debug_mode_i(1'b0),
    .debug_wfi_no_sleep_i(1'b0), .mcounteren_i(32'b0),
    .illegal_insn_o(disabled_illegal)
  );

  cv32e40p_alu alu (
    .clk(clk), .rst_n(1'b1), .enable_i(alu_enable), .operator_i(operation),
    .operand_a_i(voltages), .operand_b_i(weights), .operand_c_i(32'b0),
    .vector_mode_i(vector_mode), .bmask_a_i(5'b0), .bmask_b_i(5'b0),
    .imm_vec_ext_i(2'b0), .is_clpx_i(1'b0), .is_subrot_i(1'b0),
    .clpx_shift_i(2'b0), .ex_ready_i(1'b1), .result_o(result)
  );

  // Independent integer reference: unpack signed values, add, then clamp.
  task automatic check_arithmetic(input bit high_bytes);
    int v0, v1, w0, w1, sum0, sum1;
    logic [31:0] expected;
    v0 = $signed(voltages[15:0]);
    v1 = $signed(voltages[31:16]);
    w0 = high_bytes ? $signed(weights[15:8]) : $signed(weights[7:0]);
    w1 = high_bytes ? $signed(weights[31:24]) : $signed(weights[23:16]);
    sum0 = v0 + w0;
    sum1 = v1 + w1;
    if (sum0 > 32767) sum0 = 32767;
    if (sum0 < -32768) sum0 = -32768;
    if (sum1 > 32767) sum1 = 32767;
    if (sum1 < -32768) sum1 = -32768;
    expected = {sum1[15:0], sum0[15:0]};
    #1;
    if (result !== expected)
      $fatal(1, "Arithmetic: high=%0d v=%h w=%h got=%h expected=%h",
             high_bytes, voltages, weights, result, expected);
    checks++;
  endtask

  int edge_values [0:12] = '{-32768, -32767, -32641, -129, -128, -1,
                           0, 1, 127, 128, 32640, 32766, 32767};
  initial begin
    // Sweep every funct7; only 0 and 1 are legal under CUSTOM_1/funct3=101.
    // Vary register fields too, including x0, to ensure they do not affect decode.
    for (int function7 = 0; function7 < 128; function7++) begin
      for (int reg_index = 0; reg_index < 32; reg_index++) begin
        instruction = {7'(function7), 5'(reg_index), 5'(31-reg_index),
                       3'b101, 5'(reg_index), 7'h2b};
        #1;
        if (disabled_illegal !== 1'b1)
          $fatal(1, "Custom instruction accepted with COREV_PULP=0");
        if (function7 < 2) begin
          if (illegal || !alu_enable || !write_enable || !rega_used || !regb_used ||
              regc_used || data_request || data_write || mem_write_enable ||
              branch_control != BRANCH_NONE || operand_a_select != OP_A_REGA_OR_FWD ||
              operand_b_select != OP_B_REGB_OR_FWD ||
              vector_mode != VEC_MODE16 ||
              operation != (function7 == 0 ? ALU_SNN_ACC_LO : ALU_SNN_ACC_HI))
            $fatal(1, "Incorrect controls: instruction=%h", instruction);
        end else if (!illegal || write_enable || data_request)
          $fatal(1, "Reserved funct7 accepted or has side effects: %h", instruction);
        checks++;
      end
    end

    for (int high_bytes = 0; high_bytes < 2; high_bytes++) begin
      instruction = {7'(high_bytes), 5'd2, 5'd1, 3'b101, 5'd3, 7'h2b};
      // Existing controller suppression must still disable the ALU/write port.
      deassert_we = 1;
      #1;
      if (write_enable || alu_enable || data_request)
        $fatal(1, "Controller suppression did not disable side effects");
      checks++;
      deassert_we = 0;
      // Carry must pass between bytes WITHIN a halfword, but not between lanes.
      weights = high_bytes ? 32'h00000100 : 32'h00000001;
      voltages = 32'h123400ff; // lower lane must become 0x0100
      check_arithmetic(high_bytes != 0);
      voltages = 32'h1234ffff; // lower lane becomes 0; upper must stay 0x1234
      check_arithmetic(high_bytes != 0);
      for (int e = 0; e < 13; e++) begin
        voltages = {16'(edge_values[12-e]), 16'(edge_values[e])};
        for (int w = -128; w <= 127; w++) begin
          weights = {8'(w), 8'(-1-w), 8'(-1-w), 8'(w)};
          check_arithmetic(high_bytes != 0);
        end
      end
    end
    for (int i = 0; i < 10000; i++) begin
      instruction = {7'(i % 2), 5'd2, 5'd1, 3'b101, 5'd3, 7'h2b};
      voltages = $urandom;
      weights = $urandom;
      check_arithmetic(i % 2 != 0);
    end

    // Return to ordinary ADD after a custom instruction; its result must win.
    instruction = {7'b0, 5'd2, 5'd1, 3'b000, 5'd3, 7'h33};
    voltages = 32'h0000ffff;
    weights = 32'h00000001;
    #1;
    if (illegal || operation != ALU_ADD || result != 32'h00010000)
      $fatal(1, "Ordinary 32-bit ADD regression");
    checks++;
    $display("CUSTOM RTL PASS: %0d checks (decode, extension gate, suppression, arithmetic, ADD)", checks);
    $finish;
  end
endmodule
