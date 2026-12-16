#!/usr/bin/env bash
# Regression with Icarus Verilog (free). Vivado users: scripts/run_all_sims.tcl
# Usage: bash scripts/run_iverilog.sh            (run from project root)
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
OUT=results/iverilog; mkdir -p $OUT build
INC="-I rtl/common"
COMMON="rtl/common/qpipe_reg.v"
CORE="$COMMON rtl/ip_qgate/qgate_core.v"
total=0; passed=0; SUMMARY=$OUT/summary.txt; : > $SUMMARY
run() {   # name, iverilog args...
    local name=$1; shift
    total=$((total+1))
    if iverilog -g2005 $INC -o build/$name.vvp "$@" > $OUT/$name.compile.log 2>&1; then
        (cd sim/vectors && vvp -n ../../build/$name.vvp) > $OUT/$name.log 2>&1
        if grep -q "RESULT: PASS" $OUT/$name.log && ! grep -q "RESULT: FAIL" $OUT/$name.log; then
            passed=$((passed+1)); echo "PASS  $name" | tee -a $SUMMARY
        else echo "FAIL  $name" | tee -a $SUMMARY; fi
    else echo "FAIL  $name (compile)" | tee -a $SUMMARY; fi
}
# =========================== HADAMARD IP v2.0 =================================
HIP=rtl/ip_hadamard
HC="$HIP/hadamard_core.v"
# butterfly core: 7 number formats x DSP / multiplier-less x PIPE 0 and 3
for cfg in "8 6 0 1" "16 14 0 0" "16 14 1 1" "16 14 2 1" "24 22 0 0" "24 22 1 1" "24 22 2 1"; do
  set -- $cfg
  for M in 0 1; do for P in 0 3; do
    run had_core_w$1_r$3_s$4_m${M}_p$P -s tb_hadamard_core -P tb_hadamard_core.WIDTH=$1 -P tb_hadamard_core.FRAC_BITS=$2 \
        -P tb_hadamard_core.ROUND_MODE=$3 -P tb_hadamard_core.SATURATE=$4 -P tb_hadamard_core.MULT_STYLE=$M \
        -P tb_hadamard_core.PIPE_STAGES=$P -P "tb_hadamard_core.VEC_FILE=\"had_w$1_r$3_s$4.hex\"" $HC sim/tb_hadamard/tb_hadamard_core.v
  done; done
done
# every pipeline depth with 1 and 4 parallel lanes
for P in 1 2; do for LN in 1 4; do
  run had_core_w16_p${P}_lanes$LN -s tb_hadamard_core -P tb_hadamard_core.PIPE_STAGES=$P -P tb_hadamard_core.LANES=$LN \
      $HC sim/tb_hadamard/tb_hadamard_core.v
done; done
run had_core_w16_p3_lanes4 -s tb_hadamard_core -P tb_hadamard_core.LANES=4 $HC sim/tb_hadamard/tb_hadamard_core.v
# backward compatibility: v2.0 legacy configuration == submitted v1.0, bit for bit
run had_legacy_vs_v1 -s tb_hadamard_legacy baseline/ip/hadamard_stage_configurable/hadamard_stage_configurable.v \
    $HC sim/tb_hadamard/tb_hadamard_legacy.v
# transform engine (H on qubit subsets / Walsh-Hadamard transform)
for cfg in "0 1" "1 1" "2 1" "3 1" "3 0"; do
  set -- $cfg
  run had_wht_p$1_r$2 -s tb_hadamard_wht -P tb_hadamard_wht.PIPE_STAGES=$1 -P tb_hadamard_wht.ROUND_MODE=$2 \
      -P "tb_hadamard_wht.VEC_FILE=\"wht_p$1_r$2.hex\"" $HC $HIP/hadamard_wht.v sim/tb_hadamard/tb_hadamard_wht.v
done
run had_wht_p3_r2_q8 -s tb_hadamard_wht -P tb_hadamard_wht.PIPE_STAGES=3 -P tb_hadamard_wht.ROUND_MODE=2 \
    -P tb_hadamard_wht.MAX_QUBITS=8 -P "tb_hadamard_wht.VEC_FILE=\"wht_p3_r2_q8.hex\"" $HC $HIP/hadamard_wht.v sim/tb_hadamard/tb_hadamard_wht.v
# packaged IP top (AXI4-Stream + AXI4-Lite, both modes) and board demonstrator
run had_axi_ip -s tb_hadamard_axi $HC $HIP/hadamard_wht.v $HIP/hadamard_unit_axi.v sim/tb_hadamard/tb_hadamard_axi.v
run had_v2_fpga_top -s tb_hadamard_v2_fpga_top $HC $HIP/hadamard_wht.v rtl/top/uart_tx.v \
    $HIP/hadamard_v2_fpga_top.v sim/tb_hadamard/tb_hadamard_v2_fpga_top.v
had_passed=$passed; had_total=$total

# =========================== earlier work (QGate unit, engine, stages) =========
# ---- enhanced IP core: precision x rounding x saturation x pipeline sweep
for P in 0 1 2 3; do
  run qgate_w16_r0_s1_p$P -s tb_qgate_core -P tb_qgate_core.PIPE_STAGES=$P $CORE sim/tb_v2/tb_qgate_core.v
done
for cfg in "8 6 0 1" "16 14 1 1" "16 14 2 1" "16 14 0 0" "24 22 0 1" "24 22 1 1"; do
  set -- $cfg
  run qgate_w$1_r$3_s$4 -s tb_qgate_core -P tb_qgate_core.WIDTH=$1 -P tb_qgate_core.FRAC_BITS=$2 \
      -P tb_qgate_core.ROUND_MODE=$3 -P tb_qgate_core.SATURATE=$4 \
      -P "tb_qgate_core.VEC_FILE=\"qgate_w$1_r$3_s$4.hex\"" $CORE sim/tb_v2/tb_qgate_core.v
done
run qgate_axis -s tb_qgate_axis $CORE rtl/ip_qgate/qgate_axis.v sim/tb_v2/tb_qgate_axis.v
# ---- pipelined versions of the baseline stages
BASE_FA=baseline/rtl/full_adder.v
run full_adder_pipe   -s tb_full_adder_pipe   $BASE_FA rtl/pipelined/full_adder_pipe.v sim/tb_v2/tb_full_adder_pipe.v
run bell_state_pipe   -s tb_bell_state_pipe   $CORE rtl/pipelined/bell_state_pipe.v sim/tb_v2/tb_bell_state_pipe.v
run ghz_state_pipe    -s tb_ghz_state_pipe    $CORE rtl/pipelined/ghz_state_pipe.v sim/tb_v2/tb_ghz_state_pipe.v
run probability_pipe  -s tb_probability_pipe  rtl/pipelined/probability_calculator_pipe.v sim/tb_v2/tb_probability_pipe.v
run teleport_fsm_v2   -s tb_teleport_fsm_v2   rtl/pipelined/teleport_correction_fsm_v2.v sim/tb_v2/tb_teleport_fsm_v2.v
# ---- baseline (UNCHANGED) design files with corrected self-checking testbenches
B=baseline/rtl; BIP=baseline/ip/hadamard_stage_configurable/hadamard_stage_configurable.v
run baseline_stages   -s tb_baseline_stages $B/full_adder.v $B/bell_state.v $B/ghz_state.v $B/probability_calculator.v $BIP sim/tb_baseline/tb_baseline_stages.v
run baseline_fsm      -s tb_teleport_fsm_fixed $B/teleport_correction_fsm.v sim/tb_baseline/tb_teleport_fsm_fixed.v
run baseline_fpga_top -s tb_hadamard_fpga_top $BIP $B/hadamard_fpga_top.v sim/tb_baseline/tb_hadamard_fpga_top.v
run baseline_ip_bd    -s tb_hadamard_ip_bd $BIP sim/tb_baseline/tb_hadamard_ip_bd.v
run baseline_integration -s top_level_integration_tb_fixed $B/full_adder.v $B/bell_state.v $B/ghz_state.v $B/probability_calculator.v $BIP $B/teleport_correction_fsm.v sim/tb_baseline/top_level_integration_tb_fixed.v
# ---- programmable state-vector engine + hardware sampler
ENG="$CORE rtl/engine/qsv_engine.v rtl/engine/qsv_sampler.v"
run qsv_engine -s tb_qsv_engine $ENG sim/tb_v2/tb_qsv_engine.v
# ---- board-level top: ROM -> engine -> sampler -> UART
TOP="$ENG rtl/top/qprog_rom.v rtl/top/uart_tx.v rtl/top/uart_reporter.v rtl/top/qemu_fpga_top.v"
run qemu_fpga_top -s tb_qemu_fpga_top $TOP sim/tb_v2/tb_qemu_fpga_top.v
echo "-------------------------------------------"
echo "Hadamard IP v2.0 tests : $had_passed / $had_total PASSED" | tee -a $SUMMARY
echo "iverilog regression    : $passed / $total PASSED (all tests)" | tee -a $SUMMARY
