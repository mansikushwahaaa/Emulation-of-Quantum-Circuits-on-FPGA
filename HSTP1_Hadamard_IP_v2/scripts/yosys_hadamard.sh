#!/usr/bin/env bash
# Resource ESTIMATES of the Hadamard IP v2.0 with Yosys synth_xilinx (xc7).
# Not Vivado numbers - use scripts/sweep_hadamard.tcl in Vivado for the paper.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
OUT=results/hadamard_yosys_estimates.txt; mkdir -p build
IP=rtl/ip_hadamard
BASE=baseline/ip/hadamard_stage_configurable/hadamard_stage_configurable.v
est() {  # label top "chparam args" files...
    local label=$1 top=$2 ch=$3; shift 3
    local nodsp=""; case "$label" in *MULT_STYLE=1*) nodsp="-nodsp";; esac   # yosys ignores use_dsp
    yosys -q -p "read_verilog $*; chparam $ch $top; synth_xilinx -top $top -flatten $nodsp; tee -o build/ys.txt stat" >/dev/null 2>&1
    local blk=$(awk '/Number of cells/{buf=""} {buf=buf"\n"$0} END{print buf}' build/ys.txt)
    lut=$(echo "$blk" | grep -E "LUT[1-6] " | awk '{s+=$2} END{print s+0}')
    ff=$(echo "$blk"  | grep -E " FD[RSCPE]+ " | awk '{s+=$2} END{print s+0}')
    dsp=$(echo "$blk" | grep -E "DSP48E1" | awk '{s+=$2} END{print s+0}')
    c4=$(echo "$blk"  | grep -E "CARRY4" | awk '{s+=$2} END{print s+0}')
    printf "%-46s LUT=%5s FF=%5s DSP48E1=%3s CARRY4=%4s\n" "$label" "$lut" "$ff" "$dsp" "$c4" | tee -a $OUT
}
echo "# Yosys $(yosys -V | awk '{print $2}') synth_xilinx (xc7) ESTIMATES - not Vivado numbers" > $OUT
echo "# Vivado numbers: vivado -mode batch -source scripts/sweep_hadamard.tcl" >> $OUT
for w in "8 6 45" "16 14 11585" "24 22 2965822"; do set -- $w
  est "v1.0 hadamard_stage_configurable W=$1" hadamard_stage_configurable "-set WIDTH $1 -set FRAC_BITS $2 -set INV_SQRT2 $3" $BASE
done
for W in 8 16 24; do F=$((W-2))
  for P in 0 3; do for M in 0 1; do
    est "v2.0 hadamard_core W=$W P=$P MULT_STYLE=$M" hadamard_core "-set WIDTH $W -set FRAC_BITS $F -set PIPE_STAGES $P -set MULT_STYLE $M" $IP/hadamard_core.v
  done; done
done
est "v2.0 hadamard_core W=16 P=3 LANES=4" hadamard_core "-set LANES 4 -set PIPE_STAGES 3" $IP/hadamard_core.v
est "v2.0 hadamard_wht W=16 MAX_QUBITS=5 P=3" hadamard_wht "-set MAX_QUBITS 5" $IP/hadamard_core.v $IP/hadamard_wht.v
est "v2.0 hadamard_wht W=16 MAX_QUBITS=8 P=3" hadamard_wht "-set MAX_QUBITS 8" $IP/hadamard_core.v $IP/hadamard_wht.v
est "v2.0 hadamard_unit_axi (IP top) W=16 Q=5" hadamard_unit_axi "-set MAX_QUBITS 5" $IP/hadamard_core.v $IP/hadamard_wht.v $IP/hadamard_unit_axi.v
est "v2.0 hadamard_unit_axi ENABLE_WHT=0" hadamard_unit_axi "-set ENABLE_WHT 0" $IP/hadamard_core.v $IP/hadamard_wht.v $IP/hadamard_unit_axi.v
