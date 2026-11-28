// Matched CPU-only / CPU+HWPE system, not a PULPissimo implementation.
`timescale 1ns/1ps
module tb_hwpe;
  localparam int RAM_BYTES = 1024*1024, MAX_LATENCY = 8;
  bit clk = 0;
  always #5 clk = ~clk;
  logic rst_n = 0;
  int latency = 1;
  int cycles = 0, printed = 0, exits = 0;
  int hwpe_jobs = 0, hwpe_busy_cycles = 0, hwpe_reads = 0, bank_stalls = 0;
  byte unsigned mem [0:RAM_BYTES-1];
  string firmware;

  wire instr_req, data_req, data_we;
  wire [31:0] instr_addr, data_addr, data_wdata;
  wire [3:0] data_be;
  logic data_grant;
  logic [MAX_LATENCY-1:0] i_valid = '0, d_valid = '0;
  logic [31:0] i_data [0:MAX_LATENCY-1], d_data [0:MAX_LATENCY-1];
  wire instr_valid = i_valid[latency-1];
  wire [31:0] instr_data = i_data[latency-1];
  wire data_valid;
  wire [31:0] data_rdata;
  bit cpu_pending = 0;
  logic mmio_write_ack = 0;
  wire cpu_slot = !cpu_pending || data_valid;
  wire cpu_ram = data_addr < RAM_BYTES;
  wire cpu_hwpe = data_addr[31:12] == 20'h30000;

  wire hwpe_evt, periph_grant, periph_valid;
  wire [31:0] periph_rdata;
  wire periph_req = rst_n && data_req && cpu_slot && cpu_hwpe;
  wire [3:0] h_req, h_wen;
  wire [3:0][31:0] h_addr, h_wdata;
  wire [3:0][3:0] h_be;
  logic [3:0] h_grant;
  logic [3:0] h_valid [0:MAX_LATENCY-1];
  logic [3:0][31:0] h_data [0:MAX_LATENCY-1];
  logic [3:0] banks_used;

  cv32e40p_top #(.COREV_PULP(1), .COREV_CLUSTER(0), .FPU(0)) core (
    .clk_i(clk), .rst_ni(rst_n), .pulp_clock_en_i(1'b0), .scan_cg_en_i(1'b0),
    .boot_addr_i(32'h100), .mtvec_addr_i(32'h0), .hart_id_i(32'h0),
    .dm_halt_addr_i(32'h0), .dm_exception_addr_i(32'h0),
    .instr_req_o(instr_req), .instr_gnt_i(instr_req && rst_n),
    .instr_rvalid_i(instr_valid), .instr_addr_o(instr_addr), .instr_rdata_i(instr_data),
    .data_req_o(data_req), .data_gnt_i(data_grant), .data_rvalid_i(data_valid),
    .data_we_o(data_we), .data_be_o(data_be), .data_addr_o(data_addr),
    .data_wdata_o(data_wdata), .data_rdata_i(data_rdata),
    .irq_i(32'h0), .irq_ack_o(), .irq_id_o(), .debug_req_i(1'b0),
    .debug_havereset_o(), .debug_running_o(), .debug_halted_o(),
    .fetch_enable_i(rst_n), .core_sleep_o()
  );
  snn_hwpe #(.WEIGHTS_0213(1)) engine (
    .clk_i(clk), .rst_ni(rst_n), .evt_o(hwpe_evt),
    .tcdm_req_o(h_req), .tcdm_gnt_i(h_grant), .tcdm_add_o(h_addr),
    .tcdm_wen_o(h_wen), .tcdm_be_o(h_be), .tcdm_wdata_o(h_wdata),
    .tcdm_r_valid_i(h_valid[latency-1]), .tcdm_r_data_i(h_data[latency-1]),
    .periph_req_i(periph_req), .periph_gnt_o(periph_grant),
    .periph_add_i(data_addr), .periph_wen_i(!data_we), .periph_be_i(data_be),
    .periph_wdata_i(data_wdata), .periph_r_data_o(periph_rdata),
    .periph_r_valid_o(periph_valid)
  );

  // Four interleaved data banks, one accepted request per bank per cycle.
  // CPU data has priority, then HWPE ports 0..3. Instruction access uses a
  // separate read port, identically for both firmware variants.
  always_comb begin
    data_grant = 0;
    h_grant = 0;
    banks_used = 0;
    if (rst_n) begin
      if (data_req && cpu_slot) begin
        data_grant = cpu_hwpe ? periph_grant : 1'b1;
        if (cpu_ram) banks_used[data_addr[3:2]] = 1;
      end
      for (int p = 0; p < 4; p++) begin
        if (h_req[p] && !banks_used[h_addr[p][3:2]]) begin
          h_grant[p] = 1;
          banks_used[h_addr[p][3:2]] = 1;
        end
      end
    end
  end
  assign data_valid = d_valid[latency-1] || periph_valid || mmio_write_ack;
  assign data_rdata = periph_valid ? periph_rdata : d_data[latency-1];

  function automatic logic [31:0] read_word(input logic [31:0] address);
    int a;
    a = int'({address[31:2], 2'b00});
    if (a < 0 || a+3 >= RAM_BYTES) $fatal(1, "RAM address outside 1 MiB: %h", address);
    return {mem[a+3],mem[a+2],mem[a+1],mem[a]};
  endfunction

  initial begin
    if ($value$plusargs("latency=%d", latency)) begin end
    if (latency < 1 || latency > MAX_LATENCY) $fatal(1, "Invalid memory latency");
    if (!$value$plusargs("firmware=%s", firmware)) $fatal(1, "Missing firmware");
    foreach (mem[a]) mem[a] = 0;
    for (int i = 0; i < MAX_LATENCY; i++) begin
      i_data[i] = 0; d_data[i] = 0; h_valid[i] = 0; h_data[i] = 0;
    end
    $readmemh(firmware, mem);
    repeat (5) @(negedge clk);
    rst_n = 1;
    $display("PLATFORM: shared four-bank data RAM, separate instruction read port, latency=%0d, CPU-priority bank arbitration, polling", latency);
  end

  always @(posedge clk) begin
    if (!rst_n) begin
      i_valid <= 0; d_valid <= 0; mmio_write_ack <= 0; cpu_pending <= 0;
      for (int i = 0; i < MAX_LATENCY; i++) h_valid[i] <= 0;
    end else begin
      cycles <= cycles + 1;
      if (cycles >= 300000000) $fatal(1, "CPU+HWPE system timeout");
      for (int i = MAX_LATENCY-1; i > 0; i--) begin
        i_valid[i] <= i_valid[i-1]; i_data[i] <= i_data[i-1];
        d_valid[i] <= d_valid[i-1]; d_data[i] <= d_data[i-1];
        h_valid[i] <= h_valid[i-1]; h_data[i] <= h_data[i-1];
      end
      i_valid[0] <= instr_req;
      if (instr_req) i_data[0] <= read_word(instr_addr);
      d_valid[0] <= 0;
      mmio_write_ack <= 0;
      h_valid[0] <= h_req & h_grant;
      if (data_valid) cpu_pending <= 0;
      if (data_req && data_grant) begin
        cpu_pending <= 1;
        if (cpu_ram) begin
          d_valid[0] <= 1;
          d_data[0] <= read_word(data_addr);
          if (data_we) begin
            for (int b = 0; b < 4; b++) begin
              if (data_be[b]) mem[int'({data_addr[31:2],2'b00})+b] <= data_wdata[b*8 +: 8];
            end
          end
        end else if (cpu_hwpe) begin
          if (data_we) mmio_write_ack <= 1;
        end else if (data_addr == 32'h10000000 && data_we) begin
          mmio_write_ack <= 1;
          if (data_be[0]) begin $write("%c", data_wdata[7:0]); printed++; end
        end else if (data_addr == 32'h20000004 && data_we) begin
          if (data_wdata != 0) $fatal(1, "Firmware failed: exit=%0d", data_wdata);
          if (printed == 0 || engine.reads_in_flight) $fatal(1, "Missing output or unfinished HWPE job");
          $display("RTL PASS: program exited with code 0 (%0d simulation cycles)", cycles);
          $display("PLATFORM COUNTERS: jobs=%0d engine_busy=%0d weight_and_spike_reads=%0d bank_stalls=%0d", hwpe_jobs, hwpe_busy_cycles, hwpe_reads, bank_stalls);
          $finish;
        end else $fatal(1, "Unsupported CPU access %h", data_addr);
      end
      if (engine.state != 0 && engine.state != 7) hwpe_busy_cycles++;
      if (hwpe_evt) hwpe_jobs++;
      for (int p = 0; p < 4; p++) begin
        if (h_req[p] && !h_grant[p]) bank_stalls++;
        if (h_req[p] && h_grant[p]) begin
          if (!h_wen[p] || h_be[p] != 4'hf) $fatal(1, "Unexpected HWPE write/mask");
          h_data[0][p] <= read_word(h_addr[p]);
          hwpe_reads++;
        end
      end
    end
  end
endmodule
