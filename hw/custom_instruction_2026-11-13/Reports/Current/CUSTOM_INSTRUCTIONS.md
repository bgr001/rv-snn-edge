# Custom packed widen-and-add instructions

The modified CV32E40P now decodes two R-type instructions under CUSTOM_1.
Each selects two signed 8-bit weights, sign-extends them through dedicated
wiring inside the ALU, adds them to two signed 16-bit voltage lanes using
the existing partitioned 36-bit adder, and
saturates each result to [-32768, 32767]. The result is one 32-bit register.

## 1. Instruction fields and register contents

The instruction format is:

```text
31           25 24      20 19      15 14     12 11       7 6          0
    funct7         rs2        rs1       funct3       rd       opcode
```

| Instruction | opcode | funct3 | funct7 |
|---|---|---|---|
| snn.acc.lo | 0101011 (0x2B) | 101 (5) | 0000000 |
| snn.acc.hi | 0101011 (0x2B) | 101 (5) | 0000001 |

These names describe the instructions; the assembler has not been modified
to accept those mnemonics. The software emits them with `.insn r`.

The opcode constant OPCODE_CUSTOM_1 already exists in cv32e40p_pkg.sv.
The selected funct3 was previously illegal in this checkout. This encoding
is local to this modified core; it is not a new standard RISC-V instruction.

Both instructions use these register layouts:

```text
rs1 = [ upper voltage: 16 bits ][ lower voltage: 16 bits ]
rs2 = [ w3: 8 bits ][ w1: 8 bits ][ w2: 8 bits ][ w0: 8 bits ]
rd  = [ upper result:  16 bits ][ lower result:  16 bits ]
```

The weight arrays already store each group in memory order w0,w2,w1,w3.
Little-endian 32-bit loads put w0 in the least significant byte.

| Instruction | Weight for lower voltage | Weight for upper voltage |
|---|---|---|
| lo | rs2[7:0] (w0) | rs2[23:16] (w1) |
| hi | rs2[15:8] (w2) | rs2[31:24] (w3) |

Each instruction updates both voltage lanes. The names lo/hi describe the
selected byte position within each weight halfword, not the voltage lane.

## 2. New internal ALU operation codes: cv32e40p_pkg.sv

```systemverilog
ALU_SNN_ACC_LO = 7'b1001010,
ALU_SNN_ACC_HI = 7'b1001011,
```

These two entries extend the existing alu_opcode_e enumeration. Their
7-bit values were unused in this checkout; they distinguish the new
operations from every existing ALU operation. ALU_OP_WIDTH remains 7.

These values are internal control codes. They are not the instruction's
7-bit opcode, and they need not have the same bit pattern as funct7.
Naming an operation does not create its arithmetic hardware; the ALU
changes below supply that hardware.

## 3. Decoder recognition and controls: cv32e40p_decoder.sv

The existing `case (instr_rdata_i[6:0])` selects an instruction opcode.
Its existing OPCODE_CUSTOM_1 branch first checks COREV_PULP, then examines
instr_rdata_i[14:12], the funct3 field. The new branch is inside this check,
so both custom instructions require COREV_PULP=1.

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
      alu_operator_o     = instr_rdata_i[25] ? ALU_SNN_ACC_HI : ALU_SNN_ACC_LO;
    end
    default: illegal_insn_o = 1'b1;
  endcase
end
```

Line by logical line:

1. `3'b101` matches the new funct3 group under CUSTOM_1.
2. The nested case examines all seven funct7 bits.
3. The two listed patterns accept only funct7=0 and funct7=1. The comma
   means either pattern enters the same block.
4. `regfile_alu_we=1` requests a destination write through the existing ALU
   register-file port. It is not a memory-store enable.
5. `rega_used_o=1` marks rs1 as a source, allowing the existing dependency
   and forwarding logic to handle its voltage value correctly.
6. `regb_used_o=1` does the same for rs2, the packed weight value.
7. `OP_A_REGA_OR_FWD` selects the rs1 value, or a newer forwarded value,
   for ALU operand A. Forwarding bypasses the register file when an earlier
   instruction has produced a value that has not yet been stored there.
8. `OP_B_REGB_OR_FWD` selects the rs2 value or its forwarded replacement
   for operand B. We do not select an immediate.
9. `VEC_MODE16` partitions the existing adder into two independent 16-bit
   lanes. This uses an existing decoder output and pipeline field.
10. Bit 25 is the least significant bit of funct7. Once the full-field
   check has accepted only 0 or 1, bit 25 is sufficient to choose HI or LO.
   The chosen 7-bit internal code goes onto the existing alu_operator_o.
11. Other funct7 values set illegal_insn_o. Since the register-write
    assignment is inside the accepted case, rejected encodings retain
    the default disabled write control.

Other necessary controls already have suitable defaults at the start of
the decoder's always_comb block:

| Default | Why it fits this operation |
|---|---|
| alu_en=1 | Enable the ordinary ALU execution path |
| regfile_alu_waddr_sel_o=1 | Select rd as destination, not rs1 for post-increment |
| data_req=0 and data_we_o=0 | Do not access data memory |
| regfile_mem_we=0 | Do not select the load-result register-write path |
| ctrl_transfer_insn=BRANCH_NONE | Do not branch or jump |
| scalar_replication_o=0 | Preserve the entire packed rs2 operand |
| regc_used_o=0 | No third source register |
| mult_int_en=0, mult_dot_en=0, apu_en=0 | Use the ALU rather than another unit |

The normal default is VEC_MODE32, but our accepted custom instructions
override it with VEC_MODE16. The existing deassert_we_i
handling still suppresses ALU enable and register writes when requested
by the controller.

## 4. How the existing pipeline carries the control and data

No new decoder-to-ALU ports or pipeline registers were needed.

In cv32e40p_id_stage.sv:

- Register addresses are extracted from the existing rs1, rs2 and rd
  fields. reg_fp_a/b/d stay zero, selecting integer registers.
- The decoder's alu_operator_o connects to local signal alu_operator.
- Operand muxes select operand_a_fw_id and operand_b_fw_id according to
  the controls described above.
- Under the existing id_valid_o and alu_en conditions, the ID/EX registers
  capture `alu_operator_ex_o <= alu_operator`,
  `alu_operand_a_ex_o <= alu_operand_a` and
  `alu_operand_b_ex_o <= alu_operand_b`.
- The existing pipeline also captures destination address and write enable.

The `<=` assignments are nonblocking: the clocked registers update after
the active edge. Once those outputs update, the combinational ALU reacts
to the new operation and operands. The byte selection, extension and
addition are hardware propagation within that execution stage, not three
successive software instructions or three extra clock cycles.

cv32e40p_core.sv connects the pipelined operation to the execution stage.
cv32e40p_ex_stage.sv connects its alu_operator_i to the ALU's operator_i,
and connects the two operand registers to operand_a_i and operand_b_i.
The `_o` and `_i` suffixes mean module output and module input.

## 5. New ALU declarations: cv32e40p_alu.sv

```systemverilog
logic snn_accumulate, snn_select_hi;
logic [7:0] snn_weight_0, snn_weight_1;
logic signed [15:0] snn_extended_weight_0, snn_extended_weight_1;
logic snn_overflow_0, snn_overflow_1;
logic [31:0] snn_result;
```

- snn_accumulate is true for either custom instruction and controls the
  mux supplying the existing adder's B operand.
- snn_select_hi is the one-bit local weight-mux control.
- snn_weight_0/1 hold the selected bytes for destination lanes 0/1. Their
  suffixes describe lanes; in HI mode these contain natural weights w2/w3.
- snn_extended_weight_0/1 are signed 16-bit versions of those bytes.
- snn_overflow_0/1 indicate signed overflow in each existing adder lane.
- snn_result packs both final 16-bit lane results into one 32-bit word.

These are combinational intermediate signals. `logic` does not by itself
mean a flip-flop; there is no new clocked block here.

## 6. Local byte selection inside the ALU

```systemverilog
assign snn_accumulate = (operator_i == ALU_SNN_ACC_LO) || (operator_i == ALU_SNN_ACC_HI);
assign snn_select_hi = (operator_i == ALU_SNN_ACC_HI);
assign snn_weight_0 = snn_select_hi ? operand_b_i[15:8]  : operand_b_i[7:0];
assign snn_weight_1 = snn_select_hi ? operand_b_i[31:24] : operand_b_i[23:16];
```

The first line recognizes either custom ALU operation. Its boolean OR
produces a single local enable, not a bitwise combination of operation codes.
The second line produces 1 for HI, otherwise 0. The next two
lines describe two byte-selection muxes. `condition ? a : b` selects a
when true and b when false. Both muxes use the same control.

The existing operation signal therefore carries enough information to
generate these local selects. There is no extra low/high control wire
from the decoder. During unrelated instructions the SNN combinational
path can still have a value, but the final result mux does not select it.

## 7. Dedicated weight sign extension

```systemverilog
assign snn_extended_weight_0 = {{8{snn_weight_0[7]}}, snn_weight_0};
assign snn_extended_weight_1 = {{8{snn_weight_1[7]}}, snn_weight_1};
```

Bit 7 is each byte's sign bit. `{8{bit}}` repeats that bit eight times.
The outer concatenation places those eight copies above the original
eight bits, forming a 16-bit signed value.

For example, 0xFE represents -2 in 8-bit two's complement. These lines
produce 0xFFFE, which represents -2 in 16-bit two's complement. A positive
byte such as 0x03 becomes 0x0003.

This is dedicated sign-extension wiring inside the ALU, placed after the
weight muxes and before the shared adder. It does not use the instruction
immediate extender or reroute inputs through the existing extract/shuffle
extension hardware. It needs no additional extension-enable signal.

## 8. Feed the existing adder and select its two-lane mode

```systemverilog
assign adder_op_b = snn_accumulate ? {snn_extended_weight_1, snn_extended_weight_0} :
                   adder_op_b_negate ? (is_subrot_i ? ~{
  operand_a_i[15:0], operand_b_i[31:16]
} : operand_b_neg) : operand_b_i;
```

The first conditional is the new shared-adder input mux. For a custom
operation it packs our two extended weights into a 32-bit B operand.
For every other operation it selects the complete original B-preparation
expression, preserving the existing add/subtract/complex-operation paths.

Operand A follows its existing path. For our instruction it is the
original packed voltage value. The existing decoder defaults leave the
ABS/subrot transformations disabled for these custom operations.

The existing input-formatting logic inserts four carry-control positions
among the 32 data bits, giving 36-bit adder inputs. In VEC_MODE16 addition,
adder_in_a[18] and adder_in_b[18] are both zero. This position sits between
the two halfword lanes. Even when it receives a carry from the lower lane,
0+0+carry cannot produce a carry into the upper lane. The inserted positions
inside each halfword still allow carry to pass between its two bytes.

The actual arithmetic statement is unchanged:

```systemverilog
assign adder_result_expanded = $signed(adder_in_a) + $signed(adder_in_b);
```

The existing adder_result concatenation removes the inserted positions
and returns the two 16-bit lane results. Those results wrap modulo 65536;
signed overflow is detected separately below. The dedicated snn_sum_0/1
additions have been removed. No automatic saturation function remains.

## 9. Saturation, result packing and output selection

```systemverilog
assign snn_overflow_0 = (operand_a_i[15] == snn_extended_weight_0[15])
                     && (adder_result[15] != operand_a_i[15]);
assign snn_overflow_1 = (operand_a_i[31] == snn_extended_weight_1[15])
                     && (adder_result[31] != operand_a_i[31]);
```

Signed addition overflows exactly when both operands have the same sign
but the wrapped result has the opposite sign. Each expression checks
those two conditions and combines them with logical AND. We use bit 15
for lane 0's voltage/result sign and bit 31 for lane 1's. The sign bit of
each extended weight is bit 15 of its own 16-bit signal.

For example, 32760+127 mathematically equals 32887. The 16-bit lane result
is 0x8077, which looks negative. Both inputs were positive and the result
sign changed, so overflow_0 becomes one. Conversely, negative overflow
produces a positive-looking wrapped result.

```systemverilog
assign snn_result[15:0] = snn_overflow_0
                      ? (operand_a_i[15] ? 16'h8000 : 16'h7fff)
                      : adder_result[15:0];
assign snn_result[31:16] = snn_overflow_1
                       ? (operand_a_i[31] ? 16'h8000 : 16'h7fff)
                       : adder_result[31:16];
```

With no overflow, pass the existing adder's lane result. With overflow,
the original voltage sign selects the correct limit: a negative voltage
means negative overflow, so select 0x8000 (-32768); otherwise select
0x7FFF (32767). These assignments place both saturated lanes directly
into their respective halves of snn_result. No additional addition is
used for saturation.

The existing result mux gains one case item:

```systemverilog
ALU_SNN_ACC_LO, ALU_SNN_ACC_HI: result_o = snn_result;
```

Either custom operation selects this result. All existing result cases
continue to select their own arithmetic or logic results. No shift is
part of this custom datapath.

## 10. Returning the result to rd

The existing execution stage receives the ALU's result_o as alu_result.
When alu_en_i is active, its register-write mux assigns alu_result to
regfile_alu_wdata_fw_o. The destination address and write enable travel
through their existing pipeline/control paths.

Those signals connect to register-file write port B in the ID stage.
The register file writes on the clock edge when its write enable is
active, while preserving the architectural x0 behavior. The same result
also participates in the existing forwarding path for dependent
instructions. We did not add a separate custom writeback path.

## 11. Software encoding: snn.c

The existing inline assembly now uses:

```c
asm (".insn r 0x2B, 5, 0, %0, %0, %1" : "+r"(v) : "r"(w4));
asm (".insn r 0x2B, 5, 1, %0, %0, %1" : "+r"(v) : "r"(w4));
```

The lines are in separate functions. `.insn r` asks the assembler to emit
an R-type instruction with opcode 0x2B, funct3=5, and funct7=0 or 1.
The following operands are rd, rs1, rs2. `%0` is the register holding v,
used as both destination and first source; `%1` holds the packed weights.
`+r` means a register operand that is both read and written. `r` supplies
a register input. Each function returns the updated voltage pair.

This is the step that makes software emit our new encoding rather than
the former CUSTOM_0 encoding, which collided with a PULP branch.

### Hybrid accumulation policy for SNN_IMPL=2

The custom software path uses the same direct/batched selection policy
as the SIMD hybrid, with custom instructions in both branches:

```text
accumulate()
  |
  +-- all direct partial sums proven safe?
       |
       +-- yes: accumulate_packed() using custom snn.acc.lo/hi instructions
       |
       +-- no: accumulate_batched()
                 initialize int32 voltage_totals from original voltages
                 for each group of at most 256 active inputs:
                   zero int16 batch_sums
                   accumulate_packed() using the same snn.acc.lo/hi instructions
                   add each signed batch sum into int32 voltage_totals
                 clamp voltage_totals once into the final int16 voltages
```

The hybrid routing and batching wrapper are shared by both packed implementations.
Each implementation compiles its own accumulate_packed helper: implementation 1
uses ordinary CORE-V SIMD, and implementation 2 uses custom instructions.
Both direct and batched calls use that implementation's helper. Neither the
ordinary SIMD helper nor accumulate_wide is compiled into the custom build.

The custom packed loop issues LO for its first voltage pair and HI for its
second pair, updating four neurons with two instructions. In batched mode,
the original voltage stays in the 32-bit totals; it is not added into batch_sums.

Every prefix sum within a batch fits in signed 16 bits: the extreme
256-weight sums are -32768 and 32512. The saturating hardware therefore
never clamps within a valid batch. Between batches, only wide additions
occur; no decay, firing or clamping occurs until the whole layer sum is
ready. Mixed-sign cancellation across batches is preserved.

The direct safety check bounds every prefix using the starting voltages
and total active-input count. If it succeeds, custom instructions can update the
voltages directly without wrapping. Failing the proof does not establish
actual overflow; it selects the conservative custom-batch path.

Existing profiling counters distinguish direct custom-instruction calls and
custom-batched calls. scalar_wide remains zero for implementation 2.

## 12. Runner and validation

run_tests.py now accepts --impl 2, rejects it on the host, and automatically
sets the simulated core's COREV_PULP parameter to 1. It compiles with
rv32imc_zicsr_xcvsimd to keep the ISA options identical to the ordinary-SIMD
comparator. The custom path itself does not require xcvsimd. `.insn`
emits custom instructions without adding assembler mnemonic support.
--impl 2 defaults to hybrid, and accepts explicit --hybrid-simd. The
--batch-simd and --guarded-simd alternatives remain implementation-1 options.

The runner reads 32-bit instruction words from disassembly. The mask
0xFE00707F keeps funct7, funct3 and opcode while ignoring register fields.
Comparing those bits against both expected patterns confirms that the
firmware contains each custom instruction before running it on the RTL.
Implementation 1 must contain cv.add.h, cv.sll.sci.h and cv.sra.sci.h.
Implementation 2 must contain none of those ordinary SIMD accumulation
instructions, ensuring that neither branch silently uses the old helper.

Reproduce from the project root:

```bash
python3 Simulation/snn/test_custom_instructions.py
python3 "snn software test/run_tests.py" --target core --impl 2
python3 "snn software test/run_tests.py" --target core --impl 2 --profile
python3 "snn software test/run_tests.py" --target core --impl 1
python3 "snn software test/run_tests.py" --target core --impl 0
```

Verified on 2026-11-13 with Verilator:

- Focused decoder-to-ALU simulation: 20,759 checks. These cover all 128
  funct7 values with varying register fields, rejection when COREV_PULP=0,
  controller suppression, both byte choices, all signed int8 weights at
  selected voltage boundaries, 10,000 random operand pairs, saturation,
  lane independence, explicit byte-carry/lane-carry cases, the decoded
  VEC_MODE16 control and a transition back to ordinary ADD.
- Full core synthetic SNN suite with custom instructions: 344/344 checks.
  Both custom encodings are present and ordinary SIMD accumulation instructions are absent.
- Diagnostic custom-hybrid run: 346/346 checks, including two routing checks.
  These verify safe direct custom additions, unsafe custom batching with cross-batch
  cancellation, and no scalar-wide fallback. Across the 17 synthetic inference
  steps, counters report 26 direct calls, 8 batched calls and 0 scalar-wide calls.
- Full core existing SIMD suite: 344/344 checks.
- Full core scalar suite with COREV_PULP=0: 344/344 checks.

The focused testbench connects the real decoder operation output to the
real ALU operation input, supplies operand data directly, and compares
results with an independent integer reference. Full-core tests exercise
the actual fetch, pipeline, register and memory paths.

Logs are Simulation/snn/last_custom_instructions.log and the appropriate
last_core_*.log files in snn software test/. Builds still emit existing-core
warnings; these were not treated as a warning-free lint result. No new
hardware synthesis, FPGA timing analysis or physical-board execution was
performed. No performance improvement is claimed from correctness tests.
