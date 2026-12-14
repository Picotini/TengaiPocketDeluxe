#!/usr/bin/env bash
# Build + run the bgm_overlay Verilator testbench, then check the dumped frames.
#   scenario 0: full lifecycle of one title, every frame compared with the model
#   scenario 1: track change, same-track re-arm, ignored non-music command
#   scenario 2: Samurai Aces two-line title
#   scenario 3: Battle K-Road (horizontal game) two-line title
# First with tools/bgm/bgm_style.json (the real style), then with style_variant.json
# (top / right, other margins, timings and colours; scenarios 0, 2 and 3).
set -euo pipefail
cd "$(dirname "$0")"
RTL=../../src/fpga/pocket_rtl
OUT=$(mktemp -d)
VAR=$(mktemp -d)
python3 ../../tools/bgm/gen_bgm_data.py --style-json style_variant.json --style-out "$VAR/bgm_style.sv" >/dev/null

run() {   # run OBJDIR STYLEFILE "scenarios" [check.py args]
	local obj=$1 sty=$2 scs=$3; shift 3
	verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb_bgm_overlay \
		-Mdir "$obj" $RTL/bgm_overlay.sv $RTL/bgm_data.sv "$sty" tb_bgm_overlay.sv >/dev/null
	for sc in $scs; do
		rm -f "${OUT:?}"/*.bin
		"./$obj/Vtb_bgm_overlay" +OUT="$OUT" +SCEN=$sc | grep -E "DONE"
		python3 check.py "$OUT" --scen $sc "$@" ${PNG:+--png "$PNG"}
	done
}
echo "== style: tools/bgm/bgm_style.json"
run obj_dir $RTL/bgm_style.sv "0 1 2 3"
echo "== style: style_variant.json"
run obj_dir_variant "$VAR/bgm_style.sv" "0 2 3" --style style_variant.json
python3 ../../tools/bgm/gen_bgm_data.py --check
