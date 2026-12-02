# Who Catches the Dangerous Fault?
### Logic BIST vs. ABFT in a Quantized Neural-Network Accelerator on FPGA

Advanced Hardware Engineering (AHE), WS 2026/27, Team A1. Board: Nexys A7-100T (Artix-7 `xc7a100tcsg324-1`).

## Idea

A small AI chip that reads handwritten digits has two safety nets:

- **Logic BIST** (Built-In Self-Test): a factory test with scan chains, an LFSR pattern generator and a MISR signature.
- **ABFT** (Algorithm-Based Fault Tolerance): a checksum lane that checks every result while the chip is in use.

We break the chip one wire at a time (stuck-at-0 or stuck-at-1) and record three facts per fault:

1. Did BIST catch it?
2. Did ABFT catch it?
3. Did the answers become wrong (accuracy drop of more than 1 percentage point on the test images)?

Every fault ends in one of five classes: caught at the factory, rescued in the field, **blind zone** (harmful, caught by neither), over-testing (caught, but harmless) and harmless.

## Status

| Part | State |
|---|---|
| MNIST 14x14 data, float training, int8 model (MATLAB) | done |
| `mac_lane`, bit-exact testbench | done, PASS |
| `nn_accel` (4 MAC lanes + ABFT lane), 500 images | done, PASS, bit-exact with MATLAB |
| Saboteurs (412 fault sites, 824 faults) | done |
| Sample fault campaign (16 faults, simulation) | done |
| Logic BIST (scan chains, LFSR, MISR) | next |
| MicroBlaze system, C campaign on the board | planned |
| Full campaign, analysis, report | planned |

Detailed log: [`docs/progress.md`](docs/progress.md)

## Key numbers so far

| Item | Value |
|---|---|
| Network | MLP 196-32-10, MNIST resized to 14x14 |
| Float test accuracy (10,000 images) | 95.35 % |
| int8 test accuracy (10,000 images) | 95.34 % |
| Fixed test set for the hardware | first 500 test images, 481 / 500 correct (96.20 %) |
| Requantization shift `SH1` | 10 |
| Accumulator width needed | 18 bits (layer 1), 16 bits (layer 2); 32 bits used |
| Sample campaign (16 faults x 100 images) | 4 rescued, 3 missed (requant/argmax), 7 false alarms, 2 harmless |

## Folder structure

```
Project/
├── matlab/            MATLAB scripts (data, training, int8 model, export)
├── hdl/               Verilog sources and testbenches
│   ├── mem/           weights, images and golden results (.mem, written by export_mem.m)
│   └── sim/           waveform configurations
├── firmware/          C code for MicroBlaze (planned)
└── docs/
    ├── figures/       plots and screenshots
    ├── results/       CSV results
    └── progress.md    work log
```

## How to reproduce

### 1. MATLAB (R2025b, no toolbox needed)

Set the current folder to `Project/matlab` and run in this order:

| Script | Output |
|---|---|
| `prep_mnist` | downloads MNIST, writes `mnist14.mat` (not in the repo) |
| `train_mlp` | float network, `mlp_float.mat` |
| `quantize_int8` | int8 model, `mlp_int8.mat` |
| `export_mem` | `.mem` files in `hdl/mem` |

### 2. Vivado (2025.2)

1. Create an RTL project outside the repository, part `xc7a100tcsg324-1`.
2. Add the design sources from `hdl/`: `mac_lane.v`, `saboteur.v`, `nn_accel.v`. Do not copy them into the project.
3. Add the simulation sources: the testbenches `tb_*.v` and all files in `hdl/mem/`.
4. Set the testbench as top and run a behavioral simulation with `run all`.

| Testbench | Expected result |
|---|---|
| `tb_mac_lane` | `PASS (200 products)` |
| `tb_nn_accel` | `PASS (bit-exact with MATLAB)`, 481 / 500, 0 ABFT alarms |
| `tb_fault_campaign` | one CSV line per fault |

## Integer rules (MATLAB and Verilog use the same)

```
layer 1 : acc1 = W1q*x + b1q
          a1   = min(127, (max(acc1,0) + 2^(SH1-1)) >> SH1)   ReLU + requantization
layer 2 : acc2 = W2q*a1 + b2q
answer  : argmax(acc2), lowest index wins a tie
ABFT    : sum(acc1) = c1*x + s1   and   sum(acc2) = c2*a1 + s2
```

## Fault sites in `nn_accel`

| Sites | Location |
|---|---|
| 0 .. 191 | MAC lanes 0..3: product bits (16) + adder bits (32), 48 per lane |
| 192 .. 319 | bias adder outputs of lanes 0..3 (32 bits each) |
| 320 .. 351 | requantization outputs of lanes 0..3 (8 bits each) |
| 352 .. 355 | argmax result (4 bits) |
| 356 .. 411 | ABFT lane: product bits (24) + adder bits (32) |

## Known limits

- FPGA look-up tables are not standard cells, so coverage numbers approximate an ASIC.
- Scan chains are written by us (emulated logic BIST); FPGAs have no built-in scan.
- One small network and one data set; single permanent stuck-at faults only.

## Tools and AI use

Vivado and Vitis 2025.2, MATLAB R2025b, Git. AI tools were used for parts of the code and documentation; this is declared in the report, and every team member checked and can explain the code.
