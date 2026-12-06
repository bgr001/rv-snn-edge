`timescale 1ns/1ps

module tb_soc_verilator #(
  parameter bit USE_HWPE = 1'b1
) (
  input  logic        clk_i,
  input  logic        per_clk_i,
  input  logic        slow_clk_i,
  input  logic        rst_ni,
  output logic        eoc_o,
  output logic [30:0] exit_code_o,
  output logic [31:0] pc_o,
  output logic        core_sleep_o
);

  APB #(.ADDR_WIDTH(32), .DATA_WIDTH(32)) apb_chip_ctrl();
  assign apb_chip_ctrl.pready  = 1'b1;
  assign apb_chip_ctrl.prdata  = 32'h0;
  assign apb_chip_ctrl.pslverr = 1'b0;

  soc_domain #(
    .CORE_TYPE  (0),
    .USE_XPULP  (1),
    .USE_FPU    (0),
    .USE_ZFINX  (0),
    .USE_HWPE   (USE_HWPE),
    .SIM_STDOUT (1)
  ) i_dut (
    .slow_clk_i                (slow_clk_i),
    .slow_clk_rstn_synced_i    (rst_ni),
    .soc_clk_i                 (clk_i),
    .soc_rstn_synced_i         (rst_ni),
    .per_clk_i                 (per_clk_i),
    .per_rstn_synced_i         (rst_ni),
    .dft_test_mode_i           (1'b0),
    .dft_cg_enable_i           (1'b0),
    .bootsel_i                 (2'b00),
    .timer_ch0_o               (),
    .timer_ch1_o               (),
    .timer_ch2_o               (),
    .timer_ch3_o               (),
    .gpio_i                    ('0),
    .gpio_o                    (),
    .gpio_tx_en_o              (),
    .uart_to_pad_o             (),
    .pad_to_uart_i             ('0),
    .i2c_to_pad_o              (),
    .pad_to_i2c_i              ('0),
    .sdio_to_pad_o             (),
    .pad_to_sdio_i             ('0),
    .i2s_to_pad_o              (),
    .pad_to_i2s_i              ('0),
    .qspi_to_pad_o             (),
    .pad_to_qspi_i             ('0),
    .pad_to_cpi_i              ('0),
    .hyper_to_pad_o            (),
    .pad_to_hyper_i            ('0),
    .jtag_tap_bypass_fll_clk_o (),
    .apb_chip_ctrl_master      (apb_chip_ctrl),
    .jtag_tck_i                (1'b0),
    .jtag_trst_ni              (1'b0),
    .jtag_tms_i                (1'b0),
    .jtag_tdi_i                (1'b0),
    .jtag_tdo_o                ()
  );

  // Boot directly from Private L2 Bank 0 (0x1C00_0000) without JTAG preloading
  initial begin
    force i_dut.i_pulp_soc.s_fc_bootaddr = 32'h1C00_0000;
  end

  // Load split L2 bank hex images (0x1C00_0000 pri0, 0x1C00_8000 pri1, 0x1C01_0000 4-bank intl)
  initial begin
    string hex_dir;
    if (!$value$plusargs("HEX_DIR=%s", hex_dir)) begin
      hex_dir = "/private/tmp/pulp_verilator/hex";
    end
    $readmemh({hex_dir, "/pri0.hex"},  i_dut.i_pulp_soc.l2_ram_i.bank_sram_pri0_i.sram);
    $readmemh({hex_dir, "/pri1.hex"},  i_dut.i_pulp_soc.l2_ram_i.bank_sram_pri1_i.sram);
    $readmemh({hex_dir, "/intl0.hex"}, i_dut.i_pulp_soc.l2_ram_i.CUTS[0].bank_i.sram);
    $readmemh({hex_dir, "/intl1.hex"}, i_dut.i_pulp_soc.l2_ram_i.CUTS[1].bank_i.sram);
    $readmemh({hex_dir, "/intl2.hex"}, i_dut.i_pulp_soc.l2_ram_i.CUTS[2].bank_i.sram);
    $readmemh({hex_dir, "/intl3.hex"}, i_dut.i_pulp_soc.l2_ram_i.CUTS[3].bank_i.sram);
  end

  assign eoc_o        = i_dut.i_pulp_soc.soc_peripherals_i.s_soc_ctrl_reg_reg2hw.corestatus.eoc.q;
  assign exit_code_o  = i_dut.i_pulp_soc.soc_peripherals_i.s_soc_ctrl_reg_reg2hw.corestatus.exit_code.q;
  assign pc_o         = i_dut.i_pulp_soc.fc_subsystem_i.core_instr_addr;
  assign core_sleep_o = i_dut.i_pulp_soc.fc_subsystem_i.core_sleep;

endmodule
