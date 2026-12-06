#include "Vtb_soc_verilator.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto* top = new Vtb_soc_verilator;

    uint64_t max_cycles = 2000000;
    for (int i = 1; i < argc; i++) {
        if (std::strncmp(argv[i], "--max-cycles=", 13) == 0) {
            max_cycles = std::strtoull(argv[i] + 13, nullptr, 10);
        } else if (std::strncmp(argv[i], "+max_cycles=", 12) == 0) {
            max_cycles = std::strtoull(argv[i] + 12, nullptr, 10);
        }
    }

    top->clk_i = 0;
    top->per_clk_i = 0;
    top->slow_clk_i = 0;
    top->rst_ni = 0;
    top->eval();

    uint64_t cyc = 0;
    uint64_t sleep_cyc = 0;
    for (; cyc < max_cycles; cyc++) {
        if (cyc == 10) top->rst_ni = 1;

        top->clk_i = 1;
        if ((cyc & 1) == 0) top->per_clk_i = 1;
        if ((cyc % 100) == 0) top->slow_clk_i = 1;
        top->eval();
        if (cyc > 15 && top->core_sleep_o) sleep_cyc++;

        top->clk_i = 0;
        if ((cyc & 1) == 1) top->per_clk_i = 0;
        if ((cyc % 100) == 50) top->slow_clk_i = 0;
        top->eval();

        if (cyc > 15 && top->eoc_o) {
            std::printf("[VERILATOR] EOC reached at cycle %llu (sleep_cycles=%llu), exit_code=%u, last_pc=0x%08x\n",
                        (unsigned long long)cyc, (unsigned long long)sleep_cyc,
                        (unsigned)top->exit_code_o, (unsigned)top->pc_o);
            int rc = (top->exit_code_o == 0) ? 0 : 1;
            delete top;
            return rc;
        }
    }

    std::printf("[VERILATOR] TIMEOUT after %llu cycles, last_pc=0x%08x, eoc=%u\n",
                (unsigned long long)cyc, (unsigned)top->pc_o, (unsigned)top->eoc_o);
    delete top;
    return 2;
}
