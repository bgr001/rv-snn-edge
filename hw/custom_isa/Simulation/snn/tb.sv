// SNN test system: 1 MiB simulated RAM; see README.md for scope.
`timescale 1ns/1ps
module tb #(
  parameter bit COREV_PULP = 0,
  parameter int MAX_CYCLES = 50000000
);
  localparam int RAM_BYTES = 1024 * 1024;
  logic clk = 0;
  logic rst_n = 0;
  always #5 clk = ~clk;

  logic instr_req, instr_valid = 0;
  logic [31:0] instr_addr, instr_data = 0;
  logic data_req, data_valid = 0, data_we;
  logic [3:0] data_be;
  logic [31:0] data_addr, data_wdata, data_rdata = 0;
  byte unsigned mem [0:RAM_BYTES-1];
  string firmware;
  integer printed = 0;
  integer cycles = 0;

  cv32e40p_top #(.COREV_PULP(COREV_PULP), .COREV_CLUSTER(0), .FPU(0)) dut (
    .clk_i(clk), .rst_ni(rst_n), .pulp_clock_en_i(1'b0), .scan_cg_en_i(1'b0),
    .boot_addr_i(32'h100), .mtvec_addr_i(32'h0), .hart_id_i(32'h0),
    .dm_halt_addr_i(32'h0), .dm_exception_addr_i(32'h0),
    .instr_req_o(instr_req), .instr_gnt_i(instr_req && rst_n),
    .instr_rvalid_i(instr_valid), .instr_addr_o(instr_addr), .instr_rdata_i(instr_data),
    .data_req_o(data_req), .data_gnt_i(data_req && rst_n),
    .data_rvalid_i(data_valid), .data_we_o(data_we), .data_be_o(data_be),
    .data_addr_o(data_addr), .data_wdata_o(data_wdata), .data_rdata_i(data_rdata),
    .irq_i(32'h0), .irq_ack_o(), .irq_id_o(), .debug_req_i(1'b0),
    .debug_havereset_o(), .debug_running_o(), .debug_halted_o(),
    .fetch_enable_i(rst_n), .core_sleep_o()
  );

  function automatic logic [31:0] read_word(input logic [31:0] addr);
    int unsigned base;
    base = {addr[31:2], 2'b00};
    return {mem[base+3], mem[base+2], mem[base+1], mem[base]};
  endfunction

  initial begin
    foreach (mem[i]) mem[i] = 0;
    if (!$value$plusargs("firmware=%s", firmware)) $fatal(1, "Missing firmware");
    $readmemh(firmware, mem);
    repeat (5) @(negedge clk);
    rst_n = 1;
  end

  // Requests are granted immediately; responses arrive one cycle later.
  always @(posedge clk) begin
    instr_valid <= rst_n && instr_req;
    data_valid <= rst_n && data_req;
    if (rst_n) begin
      cycles <= cycles + 1;
      if (cycles >= MAX_CYCLES) $fatal(1, "Timeout: program did not exit");
      if (instr_req) begin
        if (instr_addr >= RAM_BYTES) $fatal(1, "Instruction address outside RAM: %h", instr_addr);
        instr_data <= read_word(instr_addr);
      end
      if (data_req) begin
        if (data_addr < RAM_BYTES) begin
          data_rdata <= read_word(data_addr);
          if (data_we)
            for (int lane = 0; lane < 4; lane++)
              if (data_be[lane]) mem[{data_addr[31:2], 2'b00}+lane] <= data_wdata[lane*8 +: 8];
        end else if (data_addr == 32'h10000000 && data_we && data_be[0]) begin
          $write("%c", data_wdata[7:0]);
          printed = printed + 1;
        end else if (data_addr == 32'h20000004 && data_we) begin
          if (data_wdata != 0) $fatal(1, "Program failed or trapped: exit=%0d", data_wdata);
          if (printed == 0) $fatal(1, "No test output");
          $display("RTL PASS: program exited with code 0 (%0d simulation cycles after reset)", cycles);
          $finish;
        end else $fatal(1, "Unsupported data access: %h", data_addr);
      end
    end
  end
endmodule
