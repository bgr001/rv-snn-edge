# Limitations of the current reports

This note records where the PULPissimo report text goes beyond what the committed
artefacts support, and what the correct statement is. The PDFs were not edited.
This file is the authoritative correction list and should travel with them.

## Timing

`reports_hwpe_impl` closes setup and hold after routing: global WNS is +12.338 ns,
the SoC clock WNS is +33.443 ns, and WHS is +0.047 ns. The hold slack is positive
but marginal and should be reported as such.

`reports_hwpe` is the post-synthesis run and does not close hold: WHS is -0.932 ns
with 2,901 failing endpoints. The sentence that both `synth_1` and `impl_1` close
setup and hold is therefore wrong. Post-synthesis hold is repaired by place and
route.

The SoC clock constraint is 10 MHz, a 100 ns period. These reports do not
characterise Fmax. Cycle counts are frequency independent, so wall-clock
throughput is not measured and should not be derived from an assumed clock.

## Cycle count

The 1,004,897-cycle result for `dvs_h96` needs a cycle limit above the old 200,000
default. The default is now 2,000,000 and a `+max_cycles` plusarg exists, but the
original run log is not committed, so the number cannot be regenerated from the
repository alone. The reported active `mcycle` of 833,699 plus 165,615 sleep
cycles is consistent with the total.

## Bit exactness

The firmware checks the final 96 hidden voltages, the final 12 output voltages,
the final 11 counts, the final prediction and 256 of 256 IRQ 26 interrupts. It
does not compare the state after each of the 256 steps. The correct statement is
that the final state and the per-step interrupt count match the golden model.
"Bit-exact across all 256 timesteps" is not supported by the committed check.

## Out-of-context numbers

The 77.53 and 55.83 MHz, 15,741 LUT and 30 DSP figures in
`SNN_HWPE_Vivado_Synthesis_Report.pdf` come from a separate standalone
out-of-context run whose sources and reports are not committed. They must not be
presented as the integrated SoC results. The integrated results are the
PULPissimo post-implementation numbers.

## Area and power

Post-synthesis utilisation is 60,308 LUTs at 95.1 percent and post-implementation
is 57,946 at 91.4 percent. The reduction happens between synthesis and
implementation, not in a single `opt_design` step.

Power is vectorless, at 10 MHz and 25 C, with Medium confidence. It is 0.367 W
for the unmodified SoC and 0.381 W for the integrated design, about 14 mW more.
It is not based on switching activity.

## Buildability

The checked-in `pulpissimo/` directory is an overlay subset, not a standalone
tree. `Bender.local` points at a partial `cv32e40p` directory with no
`Bender.yml`, and many `pulp_soc` sources are not vendored, so a fresh clone
cannot build. Use the full tree from commit `d7bbe4e`, which can be restored with
`git checkout d7bbe4e -- pulpissimo`, or apply the overlay onto an upstream
checkout.

The test and build scripts now default to paths inside the repository and accept
`PULP_ROOT`, `PULP_VERILATOR_WORK`, `RISCV_GCC`, `BENDER` and related environment
variables, but the required upstream trees are still not committed.

## Decay arithmetic

The cycle results report describes an earlier standalone engine whose decay
truncated. The integrated overlay rounds with `+2^14` before the 15-bit shift,
matching the software. The stored states in that report belong to the truncating
variant and do not describe the current overlay.

## Status of the numbers

Usable with the caveats above: post-implementation area and power, and the
integrated cycle ratio once the run log is saved.

Not usable as stated: the claim that synthesis and implementation both close
timing, the bit-exact claim across all timesteps, the out-of-context 50 MHz
figures, and any Fmax or wall-clock throughput claim.
