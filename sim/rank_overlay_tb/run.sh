#!/usr/bin/env bash
# Build + run the rank_overlay Verilator testbench.
set -euo pipefail
cd "$(dirname "$0")"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb_rank_overlay \
	-Mdir obj_dir ../../src/fpga/pocket_rtl/bgm_style.sv ../../src/fpga/pocket_rtl/rank_overlay.sv tb_rank_overlay.sv >/dev/null
./obj_dir/Vtb_rank_overlay ${OUT:+"+OUT=$OUT"}
