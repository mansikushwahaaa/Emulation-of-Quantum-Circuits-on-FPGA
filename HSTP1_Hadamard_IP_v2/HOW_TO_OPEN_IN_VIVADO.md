# How to open the project in Vivado (simple steps)

1. **Unzip** `HSTP1_Hadamard_IP_v2.zip` into a short path **without spaces**,
   for example `C:\HSTP1\`. You get the folder `C:\HSTP1\HSTP1_Hadamard_IP_v2`.
   (If you had the older project open in Vivado, close it first.)
2. **Start Vivado** (2019.1 or newer). Do not open or create any project.
3. In the **Tcl Console** at the bottom, type (forward slashes `/`, use your real path):
   ```
   cd C:/HSTP1/HSTP1_Hadamard_IP_v2
   source scripts/create_project.tcl
   ```
   Tip: if `cd` says *no such file or directory*, copy the folder path from the
   Windows Explorer address bar and type `cd {` + paste + `}`.
   Check with `pwd` - you must be in the folder that contains `scripts`, `rtl`, `docs`.
4. Wait 1-3 minutes. The console ends with `INFO: project created: ...hstp1_hadamard_v2.xpr`.
5. Later, open it again with **File > Project > Open** -> `vivado/hstp1_hadamard_v2.xpr`.

What you will see under **Sources > Design Sources**

| Item | What it is |
|---|---|
| `hadamard_v2_fpga_top` (top, bold) | board demo of the new IP (4 qubits, LEDs + UART) |
| `hadamard_ip` block design | your ORIGINAL submitted IP v1.0 (unchanged) |
| `hadamard_v2_axi` block design | **new Hadamard Unit v2.0** (AXI4-Stream + AXI4-Lite + irq) |
| `hadamard_v2_native` block design | **new Hadamard Core v2.0** with the same a_re ... out_b_im ports as v1.0 |
| `hadamard_fpga_top`, `full_adder`, `bell_state`, ... | your submitted RTL (unchanged) |

Things to try

* **Simulation**: Flow Navigator > *Run Simulation > Run Behavioral Simulation*.
  The simulation top is `tb_hadamard_axi`; the Tcl console prints `RESULT: PASS`.
  To run every testbench: `source scripts/run_all_sims.tcl`.
* **Customise the IP**: open block design `hadamard_v2_axi`, double-click
  `hadamard_unit_0` -> width, pipeline stages, rounding, DSP / multiplier-less, transform size.
* **Numbers for the paper** (LUT / FF / DSP / Fmax table): `source scripts/sweep_hadamard.tcl`
  -> `results/vivado_hadamard_sweep.csv` (takes 20-40 min).
* **Bitstream**: put your board's pins in `constraints/hadamard_v2_fpga_top.xdc`,
  then `source scripts/build.tcl`.
* **Earlier QGate unit / engine too**: `source scripts/create_project.tcl` is Hadamard-only.
  To include the earlier extras, type in the Tcl console:
  `set argv {xc7a12tcpg238-3 1}; set argc 2; source scripts/create_project.tcl`
* **Different FPGA part**: `set argv {<your-part>}; set argc 1; source scripts/create_project.tcl`
