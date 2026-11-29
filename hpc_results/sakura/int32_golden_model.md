# 32-bit membrane model: software half

Item 12 has a software half and a hardware half. The software half is done.

The training script now accepts --v-bits 32. It uses a signed 32-bit membrane
limit of 2147483647 and a Q31 decay table so the decay multiplier does not
collapse at the old Q15 cutoff. Header export is deferred because the hardware
datapath cannot support this configuration yet.

Local verification: the default full-data smoke still gives 0.5035 with
max_v 11135. A tiny --v-bits 32 run reports the 2147483647 limit, gate PASS,
integer clock and event agreement, and deferred header export.

What remains blocked: the RTL change itself. The HWPE state registers, decay
multiplier, accumulate/saturate path and any involved custom instruction all
need a 32-bit datapath, followed by synthesis and timing verification. That
requires the hardware toolchain and is not possible from Sakura or this host.
