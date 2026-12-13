# 2D FDTD Electromagnetic Solver on FPGA (Kria KV260)

A project implementing a 2D finite-difference time-domain
electromagnetic simulation on the programmable logic of the
AMD Kria KV260 FPGA.
The device's 18 Mb of URAM holds an entire 256x256 simulation grid on chip,
so once the pipeline fills it streams continuously, with no off-chip DRAM
bottleneck. This repo contains v1, which updates a 2x2 block of cells per
clock cycle across the full 256x256 grid and is verified on hardware
against a Python reference (bitstream and PYNQ scripts included), and
v2, an in-progress RTL redesign with a modular architecture, a 4x4 update
block (16 cells per cycle instead of 4), and PML absorbing boundaries.

## Status
v1 simulated and verified on KV260, currently pushing timing past 400 MHz
for core FDTD logic of design before adding AXI interface.

## Example Result: Ring Resonator

The following simulation is v1 running on the KV260, the corresponding files
and instructions to run them are located [here](v1-2x2/board). No smoothing
was done, a basic absorbing boundary layer was created with the field
constants. Ring has ε<sub>r</sub> = 5 (n ≈ 2.24). 

![Ring resonator test on hardware](docs/images/ring_resonator_showcase.png)

## Documentation

- [Design decisions](docs/design-decisions.md): why certain choices were made,
and what alternatives were considered
- [Interface table](docs/interfaces.md): signal bundles, widths, and
latencies for each module
- [Debugging write-ups](docs/debugging/README.md): selected bugs found
when working on v1 and how I traced them
- [adding PML](docs/pml.md): the PML equations used in v2

## Background

The following outlines the basics of 2D FDTD, the coordinates used in this
design
are also specified (left-handed, x increases right, y increases downwards).

![FDTD brief explanation](docs/images/background.drawio.png)

In short, instead of analytically solving Maxwell's equations for some system
(very hard), FDTD discretizes the equations and solves for E and H fields
staggered in space at alternating half time steps.

## Design

Each half time step, a 4x4 group of E values or Hx and Hy values is updated,
sweeping across the grid in row-major order. Certain field values need to be
held between cycles for use in a future set of calculations, design
choices need to be made to handle these and other issues like
calculations at boundaries and the 257th H indices. These are described in
detail [here](docs/design-decisions.md). The two figures below show
how each pass works, and how the edge cases are handled. Note that the H
pass occurs before E as is conventional, the diagrams begin with the E pass
because there are only the Ez values at the cell centers to calculate,
so it's a bit simpler to understand first than the H pass which updates
both Hx and Hy values on the edges of each cell.

### E Pass:

![E Pass diagram](docs/images/e_pass_diagram.drawio.png)

### H Pass:

![H Pass diagram](docs/images/h_pass_diagram.drawio.png)

### Architecture

![4x4 PML Design Block Diagram](docs/images/4x4_block_diagram.drawio.png)


## Future Work
+ As soon as v2 is running succesfully on the board, I plan to work on
adding different
source injection methods (currently v1 and the v2 design only support
setting initial field values, technically the PS side can inject fields one
step at a time, but of course that is completely impractical).

+ Increasing throughput, I was holding the mistaken belief that my v2 design
is bound by URAM bandwidth, but that isn't actually true since I'm only writing
one field type at a time, so I've only used half, assuming the reads are
perfectly shared, which I'm not convinced is possible, however at the very
least the cells per cycle can be close to doubled, if not actually doubled
if the reads work out, by directly cascading the updated H values of the
first half step into the calculations for the second half step E updates.
That being said, the increased complexity would likely hurt timing but
it could still be pipelined reasonably, so it would definitely be worth it.
Another way to increase throughput would be increase the grid size and
calculate larger chunks (like 4x6), since there are some URAMs to spare,
however all this really means is increasing the grid size, which is certainly
useful, but it doesn't make each full sweep faster.

To truly bypass the URAM bandwidth limitations (if I actually hit them by
calculating both half steps together, there need to be timesteps that are
skipped (never read from
or written into memory). The overlapping tiling with ghost halos method
for splitting up large arrays and computing multiple timesteps would not
work well with the small grid size (each timestep requires the ghost
boundary that is discarded to be one cell thicker, so to have a worthwhile
ratio of valid center cells to discarded edge cells, very large chunks of
the array would have to be buffered and operated on, using up too many
resources). Instead, a row by row unrolling method would likely be the best
choice since it has no redundant calculations and more importantly requires
less massive buffers for the data. As an example, for skipping 8 timesteps,
a 64x64 block (which is already 1/16 of the entire grid) would need to be
stored in distributed memory and operated on just to achieve 
$\frac{48^2}{64^2} = 56.25\%$ efficiency, whereas a row by row method would
only use a fraction of that in shift registers (effectively 8x256 cells)
without any discarded values. (In each case I am neglecting additional
registers that I can't account for right now without actually designing the
pipeline, these numbers are just a baseline, in reality I think it will be
higher, which is why I'm not confident an 8 step deep row by row version
would actually fit.