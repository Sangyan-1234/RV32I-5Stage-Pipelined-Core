# 5-Stage Pipelined RISC-V (RV32I) Processor Core

A synthesizable 5-stage pipelined 32-bit RISC-V (RV32I subset) processor core implemented in Verilog HDL with data forwarding, load-use hazard stalling, and branch flushing.

## Key Features & Architecture
- **Architecture:** 32-bit Harvard architecture with separate instruction (`imem`) and data (`dmem`) memories.
- **Pipeline Stages:** `IF` (Instruction Fetch) → `ID` (Instruction Decode) → `EX` (Execute) → `MEM` (Memory Access) → `WB` (Write Back).
- **Register File:** 32 × 32-bit general-purpose registers (`x0`–`x31`) with `x0` hardwired to `0`.
- **Supported Instructions (RV32I Subset):** `ADD`, `SUB`, `AND`, `OR`, `SLT`, `ADDI`, `LW`, `SW`, `BEQ`, and `NOP`.
- **Immediate Generator:** Sign-extended decoding for I-type, S-type, and B-type instructions.

## Hazard Handling
- **Data Forwarding Unit:** Resolves RAW (Read-After-Write) hazards from **EX/MEM** (`2'b10`) and **MEM/WB** (`2'b01`) stages without stalling ALU-to-ALU instructions.
- **Load-Use Hazard Detection:** Detects `LW` → dependent instruction hazards and automatically inserts a 1-cycle pipeline stall (bubble).
- **Control Hazard Flush:** Resolves `BEQ` in the `EX` stage and flushes `IF/ID` and `ID/EX` pipeline registers on taken branches.

## Verification & Results
- **Testbench:** Self-checking Verilog testbench (`tb_rv32i.v`) validating `ADDI`, EX-to-EX forwarding (`ADD`), memory read/write (`SW`/`LW`), and load-use stalling.
- **Observed Output (Vivado XSim):**
  - `x1 = 10` (Expected: `10`) — `ADDI`
  - `x2 = 20` (Expected: `20`) — `ADDI`
  - `x3 = 30` (Expected: `30`) — `ADD` (EX-EX Forwarding)
  - `x4 = 30` (Expected: `30`) — `SW` / `LW` Memory Path
  - `x5 = 40` (Expected: `40`) — `ADD` (Load-Use Stall)
  - Console Status: `==== RV32I PIPELINE PASSED ====`

## Simulation Waveform & Synthesis Views
- **Behavioral Simulation Waveform:**
  ![Simulation Waveform](docs/waveform.png)
- **Elaborated RTL Schematic:**
  ![RTL Schematic](docs/schematic.png)
- **Target Device Floorplan (`xc7a35tcpg236-1`):**
  ![Device Floorplan](docs/device_floorplan.png)

## Tools & Environment
- **HDL:** Verilog
- **EDA Tool:** Xilinx Vivado 2025.2 (XSim Behavioral Simulation, Elaborated RTL Analysis, Synthesis)
- **Target Device:** Xilinx Artix-7 (`xc7a35tcpg236-1`)
- **CLI Alternative:** Icarus Verilog + GTKWave
- **Version Control & Docs:** Git, GitHub, Markdown

## Repository Structure
- `rv32i_pipeline.v` — Synthesizable 5-stage pipelined RV32I core
- `tb_rv32i.v` — Self-checking behavioral testbench
- `docs/waveform.png` — Vivado XSim behavioral waveform
- `docs/schematic.png` — Elaborated RTL schematic
- `docs/device_floorplan.png` — Artix-7 target device view
- `README.md` — Project documentation

## How to Run
- **Vivado:** Create an RTL project targeting `xc7a35tcpg236-1`, add `rv32i_pipeline.v` (Design Source) and `tb_rv32i.v` (Simulation Source), and run **Behavioral Simulation**.
- **Icarus Verilog:**
  ```bash
  iverilog -o rv32i_sim rv32i_pipeline.v tb_rv32i.v
  vvp rv32i_sim
  gtkwave rv32i.vcd
