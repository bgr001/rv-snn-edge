# Custom instructions vs ordinary SIMD
## Measured cycles and the design behind them
**CV32E40P SNN project | 13 November 2026**

The custom implementation uses the new instructions for both safe direct additions and batched additions. On the ten recorded digits it saves 1,506,740 cycles (13.68%). On the synthetic tests it saves 687,695 cycles (15.51%). Both versions produce the expected results.

### What is being compared?

| Version | Safe direct additions | When batching is needed |
| --- | --- | --- |
| Ordinary SIMD, implementation 1 | Existing CORE-V SIMD | Existing CORE-V SIMD |
| Custom hybrid, implementation 2 | New widen-and-add instructions | Same new instructions in batches |

SIMD means one instruction operates on multiple values. Both versions use the same hybrid policy: direct addition when every intermediate sum is proven safe; zero-initialized batches otherwise. Implementation 1 uses ordinary SIMD in both branches. Implementation 2 uses custom instructions in both branches; it does not use the ordinary SIMD accumulation loop.

### Main results: total inference cycles

| Workload | Ordinary SIMD | Custom hybrid | Measured change |
| --- | --- | --- | --- |
| 10 recorded N-MNIST digits | 11,015,151 | 9,508,411 | 13.68% fewer cycles |
| 4 synthetic stress sequences | 4,433,139 | 3,745,444 | 15.51% fewer cycles |

Lower cycle counts mean less work at the same clock. The recorded result is a 1.158x speedup; the synthetic result is 1.184x. These results replace the earlier report, which measured a mixed ordinary-SIMD/custom-batch implementation.

### A fair comparison

Both use the same modified RTL, COREV_PULP=1, FPU=0, the same compiler options and the same simulated memory timing. The ordinary-SIMD program does not emit the new instructions. This isolates software use of the extension; it does not compare FPGA area or achievable clock frequency.

All timing figures above come from unprofiled runs. Separate diagnostic runs provide path counts, not performance totals.


<!-- pagebreak -->

## Where the cycles changed

### Recorded inputs: one fixed example of each digit

| Digit | Ordinary SIMD cycles | Custom hybrid cycles | Cycles saved |
| --- | --- | --- | --- |
| 0 | 1,307,444 | 1,125,723 | +181,721 |
| 1 | 558,850 | 490,637 | +68,213 |
| 2 | 1,208,284 | 1,042,055 | +166,229 |
| 3 | 1,477,445 | 1,270,563 | +206,882 |
| 4 | 904,551 | 783,188 | +121,363 |
| 5 | 1,146,482 | 989,612 | +156,870 |
| 6 | 1,244,532 | 1,071,136 | +173,396 |
| 7 | 910,082 | 788,357 | +121,725 |
| 8 | 1,285,879 | 1,106,538 | +179,341 |
| 9 | 971,602 | 840,602 | +131,000 |
| Total | 11,015,151 | 9,508,411 | +1,506,740 |

Positive savings mean the custom hybrid used fewer cycles; negative savings mean it used more. Both versions matched all 385 active-step reference states and predicted all ten selected labels correctly. The inputs contain 42,568 exported events. This is a small fixed subset, not a whole-dataset accuracy result.

### Synthetic inputs: batching is exercised more often

| Sequence | Ordinary SIMD cycles | Custom hybrid cycles | Cycles saved |
| --- | --- | --- | --- |
| 1 | 83,649 | 72,441 | +11,208 |
| 2 | 111,633 | 96,136 | +15,497 |
| 3 | 2,814,109 | 2,374,939 | +439,170 |
| 4 | 1,423,748 | 1,201,928 | +221,820 |
| Total | 4,433,139 | 3,745,444 | +687,695 |

### Which paths actually executed?

The corrected custom build selected **769 direct custom calls and 1 custom-batched call** on the recordings. On the synthetic inputs it selected **26 direct custom calls and 8 custom-batched calls**. Both branches use the new instructions. A batched call can contain several batches; an empty call performs no additions. Both layers are counted.

The earlier mixed version used custom instructions only in the batched branch, leaving almost all recorded calls on ordinary SIMD. That explained its negligible recorded gain. The corrected version can reduce instruction count in the common direct branch too. Different input counts and batching overhead still affect the end-to-end gain; this is not an isolated instruction-latency measurement.


<!-- pagebreak -->

## Design decisions and instruction decoding

The hardware combines byte selection, sign extension and two lane additions into one custom operation. It performs no shift. Two instructions update four neurons: one selects the low byte of each weight halfword; the other selects the high byte.

### Keep the existing weight representation

```text
rs1: [ upper voltage: 16 bits ][ lower voltage: 16 bits ]
rs2: [ w3: 8 bits ][ w1: 8 bits ][ w2: 8 bits ][ w0: 8 bits ]
LO:  lower voltage + w0; upper voltage + w1
HI:  lower voltage + w2; upper voltage + w3
```

### Choose an unused CUSTOM_1 encoding

| Instruction | Opcode | funct3 | funct7 |
| --- | --- | --- | --- |
| snn.acc.lo | 0x2B | 101 | 0000000 |
| snn.acc.hi | 0x2B | 101 | 0000001 |

This group was unused in the current decoder. The former CUSTOM_0 proposal collided with an existing PULP branch. These local instructions use the R-type format with two register sources and one destination.

### Use the existing seven-bit ALU-control signal

```systemverilog
ALU_SNN_ACC_LO = 7'b1001010,
ALU_SNN_ACC_HI = 7'b1001011,
```

These are new internal operation values in cv32e40p_pkg.sv:92, not instruction opcodes. The decoder recognizes CUSTOM_1, then this new funct3 branch at cv32e40p_decoder.sv:2011:

```systemverilog
3'b101: begin
  unique case (instr_rdata_i[31:25])
    7'b0000000, 7'b0000001: begin
      regfile_alu_we      = 1'b1;
      rega_used_o         = 1'b1;
      regb_used_o         = 1'b1;
      alu_op_a_mux_sel_o  = OP_A_REGA_OR_FWD;
      alu_op_b_mux_sel_o  = OP_B_REGB_OR_FWD;
      alu_vec_mode_o     = VEC_MODE16;
      alu_operator_o     = instr_rdata_i[25]
                         ? ALU_SNN_ACC_HI : ALU_SNN_ACC_LO;
    end
    default: illegal_insn_o = 1'b1;
  endcase
end
```

The controls mark both sources as used, select register/forwarded operands, request writing rd, partition the adder into two halfword lanes, and select LO or HI. Other funct7 values remain illegal. This branch requires COREV_PULP=1. Existing defaults disable memory requests and branches.


<!-- pagebreak -->

## New ALU wiring, existing adder

Source: cv32e40p/rtl/cv32e40p_alu.sv, starting at line 83.

### Derive local mux selects from operator_i

```systemverilog
assign snn_accumulate = (operator_i == ALU_SNN_ACC_LO)
                    || (operator_i == ALU_SNN_ACC_HI);
assign snn_select_hi = (operator_i == ALU_SNN_ACC_HI);
assign snn_weight_0 = snn_select_hi ? operand_b_i[15:8]
                                  : operand_b_i[7:0];
assign snn_weight_1 = snn_select_hi ? operand_b_i[31:24]
                                  : operand_b_i[23:16];
```

The first comparison recognizes either custom operation. The second selects the high/low weight bytes. These controls are generated inside the ALU from the existing operation input; no extra decoder-to-ALU control port was added.

### Add dedicated sign-extension wiring

```systemverilog
assign snn_extended_weight_0 = {{8{snn_weight_0[7]}}, snn_weight_0};
assign snn_extended_weight_1 = {{8{snn_weight_1[7]}}, snn_weight_1};
```

Each line copies the selected byte's sign bit into the upper eight positions. For example, 0xFE (-2) becomes 0xFFFE (-2). This wiring is inside the ALU. It avoids rerouting our weights through the existing extract/shuffle extension path.

### Feed the existing partitioned adder

The adder's operand-B mux now selects the two extended weights for a custom operation. For all other operations, its complete original input-preparation expression remains selected. The essential new branch is:

```systemverilog
adder_op_b = snn_accumulate
           ? {snn_extended_weight_1, snn_extended_weight_0}
           : /* existing operand-B preparation */;
```

The display above abbreviates only the existing alternative. The actual shared arithmetic statement is unchanged:

```systemverilog
assign adder_result_expanded =
    $signed(adder_in_a) + $signed(adder_in_b);
```

Its 36-bit inputs contain 32 data bits and four carry-control positions. VEC_MODE16 blocks carry between halfwords while allowing carry between bytes within a halfword. Thus one existing addition performs two independent lane additions. We removed the two dedicated 17-bit additions from the initial implementation.

### Existing pipeline and register writeback

The decoder's operation and operands pass through the existing ID/EX registers. The execution stage connects them to operator_i, operand_a_i and operand_b_i. The custom result returns through the existing ALU result and register-file write port, including normal forwarding and x0 handling. No custom pipeline stage was added.


<!-- pagebreak -->

## Saturation and hybrid software

Sources: cv32e40p_alu.sv:197 and snn software test/snn.c:253.

### Detect overflow after the shared lane addition

```systemverilog
assign snn_overflow_0 =
    (operand_a_i[15] == snn_extended_weight_0[15])
 && (adder_result[15] != operand_a_i[15]);
assign snn_result[15:0] = snn_overflow_0
    ? (operand_a_i[15] ? 16'h8000 : 16'h7fff)
    : adder_result[15:0];
ALU_SNN_ACC_LO, ALU_SNN_ACC_HI: result_o = snn_result;
```

The first two assignments are the lower-lane implementation; the upper lane has the equivalent logic. Equal-sign inputs producing an opposite-sign result indicate signed overflow. The mux selects -32768 or 32767 on overflow, otherwise the lane result. The last line is in the ALU's result-selection case. No extra addition or automatic saturation function is used.

### Emit the two encodings from C

```c
asm (".insn r 0x2B, 5, 0, %0, %0, %1" : "+r"(v) : "r"(w4));
asm (".insn r 0x2B, 5, 1, %0, %0, %1" : "+r"(v) : "r"(w4));
```

These lines belong to separate LO/HI helper functions. The operands after funct7 are rd, rs1 and rs2. The voltage register is both read and written; the weight register is read. The assembler need not know new mnemonics because .insn emits their bits directly.

The custom batch loop updates four neurons with:

```c
uint32_t packed_weights = *row++;
voltage_pairs[0] = snn_acc_lo(voltage_pairs[0], packed_weights);
voltage_pairs[1] = snn_acc_hi(voltage_pairs[1], packed_weights);
voltage_pairs += 2;
```

### Preserve exact accumulation with hybrid selection

Safe calls use custom instructions directly on the voltage pairs. Otherwise, software keeps the original voltage in int32 totals, zeros an int16 batch buffer, and applies the same custom instructions to at most 256 weights. It adds each completed batch into the wide totals and clamps once after all batches.

The direct safety proof ensures that hardware saturation never activates on the direct branch. Every batch prefix also fits: the extreme 256-weight sums are -32768 and 32512. Thus later positive and negative batches can cancel without losing information. Neither hybrid uses a scalar-wide fallback.

For each four-neuron group, ordinary SIMD needs three extraction/extension instructions and two packed additions. The custom loop needs two combined instructions. Loads, stores, loop work and batching overhead remain, so the instruction reduction is not a guaranteed end-to-end speedup.


<!-- pagebreak -->

## How the measurement and correctness checks work

### Timing scope

Firmware reads mcycle immediately before and after each snn_process_step() and sums those intervals. This includes input filtering, decay, accumulation, firing, spike counting and bitmap clearing, plus measurement overhead. It excludes host preprocessing, startup, reset between samples, result checking and printing. It is end-to-end inference timing, not an isolated custom-instruction latency measurement.

Both timed builds use -O2, -march=rv32imc_zicsr_xcvsimd and -mabi=ilp32, COREV_PULP=1, FPU=0, and phase profiling disabled. The testbench has 1 MiB RAM, immediate grants and one-cycle responses. Every sample starts from zero state. Both runs use the same weights, events and reference states.

### Correctness evidence

| Check | Result |
| --- | --- |
| Recorded ordinary SIMD and custom hybrid | 712/712 each; 10/10 selected labels |
| Synthetic ordinary SIMD and custom hybrid | 344/344 each |
| Diagnostic custom recorded/synthetic runs | 714/714 and 346/346, with routing checks |
| Focused real decoder-to-ALU testbench | 20,759 checks passed |

The focused testbench compares against independent wide integer addition followed by numerical clamping. It covers signed weights, byte choices, saturation, invalid encodings and carry isolation. Full-core tests exercise fetch, registers, forwarding and writeback. The runner verifies native SIMD in implementation 1, both custom encodings in implementation 2, and absence of ordinary SIMD accumulation instructions in implementation 2.

### Reproduce from the project root

```bash
python3 "snn software test/run_tests.py" --target core --impl 1 --dataset nmnist
python3 "snn software test/run_tests.py" --target core --impl 2 --dataset nmnist
python3 "snn software test/run_tests.py" --target core --impl 1
python3 "snn software test/run_tests.py" --target core --impl 2
```

Add --profile to a separate implementation-2 run for path counts; do not substitute its cycles for the unprofiled comparison. Run Simulation/snn/test_custom_instructions.py for the focused RTL checks.

### Sources and limits

RTL: cv32e40p/rtl/include/cv32e40p_pkg.sv, cv32e40p_decoder.sv and cv32e40p_alu.sv. Software: snn software test/snn.c, snn.h, run_tests.py and test_main.c. Detailed code explanations are in Reports/Current/CUSTOM_INSTRUCTIONS.md. Code excerpts here are formatted for readability.

Evidence logs are last_core_1_nmnist_hybrid.log, last_core_2_nmnist_hybrid.log, last_core_1_hybrid.log and last_core_2_hybrid.log under snn software test/. Diagnostic logs add _profile. The focused test log is Simulation/snn/last_custom_instructions.log.

These are deterministic RTL simulations, not physical FPGA measurements. Synthesis, maximum clock frequency, area and power have not been measured. Existing build warnings remain. The results apply to these fixed inputs; they do not establish a general speedup on all SNN workloads.


<!-- Source snapshot: SHA-256 for reproducibility; not a PDF page. -->

- `cv32e40p/rtl/include/cv32e40p_pkg.sv`: `1f57e45dbd2a7cc4b06896ab9ce8a59591123d9e8a71542b97a07b4835a353e1`
- `cv32e40p/rtl/cv32e40p_decoder.sv`: `f619e380f96eae9c03521eb07592519d401513ff2316f86e7ea15dda86d8817b`
- `cv32e40p/rtl/cv32e40p_alu.sv`: `c47b318012a6da61943c4dce9285ba363ce4a59fac312f06b3580de32ce75ea7`
- `cv32e40p/rtl/cv32e40p_id_stage.sv`: `98b246d9ada45a7073d217d5c3bbc86941ee76bb00e7e0edda61d3bbec83728e`
- `cv32e40p/rtl/cv32e40p_ex_stage.sv`: `1510df315721b370c2d86b1c1d134a3ff6beefba2d072de7a4a611e3ecffb753`
- `snn software test/snn.c`: `e417b5a03864a986263f9098d609f4507c3cbf136b1faa78d2e1cc7ac80ad8d9`
- `snn software test/snn.h`: `80e5a540c902679f244ecc07cac89a57e70749238129d2cd5f4fa24dea2593c2`
- `snn software test/run_tests.py`: `f8ca662a91347253dfce181631a3385ee1b3427b1a468d87fb59bde0b99c388a`
- `snn software test/test_main.c`: `899705f7911b5873a987fa4ec94b138298404e11ac20d0223aaaa6e2e0e57513`
- `snn software test/snn_params.h`: `15b46fb46d8f4c9810dcbf669efc860d065f934f6f32a1f120b734ad5c4669cb`
- `snn software test/snn_nmnist_vectors.h`: `0963f5f76397ba422628e86586da7a7a61a0ee8daa4bf25d79e0483c7d2e97cf`
- `snn software test/snn_smoke_vectors.h`: `fd3c02d858179df9cc75a4da2bfffec97a6f52cd7069457767741ee081b5b814`
- `Simulation/snn/tb.sv`: `26bf34a68cf65b92f7ec8fb71f1898d9ffb520b04bdbc554c7b337a0c24ddd3a`
- `Simulation/snn/custom_instructions_tb.sv`: `5c70b82317da8cc402cc02b0f2e613b24c35dfa289a1dc5090d9b4c14afa5ef5`
- `snn software test/last_core_1_nmnist_hybrid.log`: `15f0c3379655bd593653f20c926e7fb85e0dbc23f7edcb36790706c07f62a554`
- `snn software test/last_core_2_nmnist_hybrid.log`: `d5f421ff630dd5c44d260bb659070fdb92c586b0c9f0e35daba6f21ee605c21f`
- `snn software test/last_core_1_hybrid.log`: `a7dd831d1ffe5f6d85cb391ca2c8ac918ffa858017235f5db09e752900b7e5f8`
- `snn software test/last_core_2_hybrid.log`: `4409fb11ab9270589e72d498e7af52d80d206d598938e096181c1799b36ab108`
- `snn software test/last_core_2_nmnist_hybrid_profile.log`: `2b45330294b095e257c9a80b81d9eb3e4ababbd414e5a6d070f83d212c182d51`
- `snn software test/last_core_2_hybrid_profile.log`: `6d4bf5c4d932793cf9a4a7094414a5f2b29e7630d7fb341718d85351440f2dfd`
