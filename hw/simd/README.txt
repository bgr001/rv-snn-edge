SIMD INTEGRATION AND PERFORMANCE - 12 NOVEMBER 2026

START WITH:
Report/SNN_SIMD_Integration_and_Performance_Report.pdf

The report explains why accumulation was targeted, how SIMD was integrated,
which compiler and core settings enable it, why inline assembly was added,
and how the compiled instructions and results were checked. It compares all
SIMD versions against the non-SIMD software. Overflow is a supporting issue.

MEASURED TOTALS FOR THE SAME TEN RECORDINGS:
Non-SIMD:          33,712,032 cycles
Guarded SIMD:      11,152,366 cycles
Batched SIMD:      11,708,005 cycles
Dynamic SIMD:      11,015,151 cycles

Dynamic SIMD is 3.06 times as fast as non-SIMD (67.33% fewer cycles).
The extra improvement over guarded SIMD is 1.23% fewer cycles.
All four runs passed 712 checks. The ten selected recordings are a small
benchmark subset, not a full-dataset accuracy measurement.

RESULTS/ contains the four performance logs and the separate dynamic profiling
log. The profiling log is diagnostic; its cycles are not the performance totals
above. SIMD_disassembly.txt contains the compiled native SIMD loop shown in
the report. Search for accumulate_packed or cv.add.h to inspect it.

SOURCE/ contains the actual implementation and integration files for review:
snn.c, snn.h, run_tests.py, test_main.c, and tb.sv. This is a report/evidence
package, not the complete runnable project. Model/data headers, dataset export
scripts, processor RTL, and toolchain dependencies remain in the full project.

Source/run_tests.py now imports the smoke-vector generator and include headers
from hw/custom_isa/sw, and it builds core targets with hw/custom_isa RTL. A host
run needs only a C compiler. A core run needs a RISC-V compiler, found through
RISCV_GCC or on PATH, and exits with a clear message when none is present. The
synthetic host run checks 344 comparisons and the recorded host run checks 712,
and each run rejects a different total.

The N-MNIST runtime rejects an event whose 6-bit x or y field falls outside the
34 by 34 grid before it computes a bitmap or weight index, because 34 is not a
power of two and a mask cannot bound a 6-bit field. The recorded host run
compares all twelve stored V2 lanes, including the two padded output slots, and
keeps the counters at the ten real classes. The step gap uses plain unsigned
32-bit subtraction, which stays correct when a 32-bit counter wraps.
