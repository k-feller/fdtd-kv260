## Design Decisions
+ **The entire grid is swept across for each timestep.** Because all of
the data is stored on-chip, methods like overlapping tiling to calculate
multiple timesteps over a given area to reduce off-chip bandwidth
bottlenecks are unneeded (and result in redundant calculations). That
being said, the current 4x4 design is bound by the bandwidth of the on-chip
memory blocks, which can be bypassed by similar methods
[in the future](../README.md#future-work).

+ **The fields are 27 bits and the constants are 18 bits.** The DSP slices
on the KV260 support up to a 27 bit signed and 18 bit signed value as the
multiplication inputs. For the 18 bit constants, I chose 16 fractional bits
to leave an integer bit to precisely represent 1 for Ca (lossless dielectric). 
I considered storing
the complement or having a special flag stored along the field values (there
is an extra 18 bits in the 72 bit words when storing 2 field values),
however in each case the extra logic did not seem worth it considering the
precision with 16 fractional bits is already higher than material tolerances.
For the fields, the fixed point format isn't important since the field units
can be defined as anything, the only important thing is consistency. I chose
1 integer bit and 25 fractional bits.

+ **Why 256x256? (And general discussion of the uram allocation)** Because
of the URAM block sizes, not because the method
inherently requires a power of 2, although for 4x4 a multiple of 4 is
necessary. Each individual URAM block can be configured to have widths up
to 72 bits. Given the data widths listed above, that means 2 field values
(54 bits) can be read per cycle. (In simple dual port, no need for true dual
port since the same amount of updated field data will be written back in
each cycle as well). So since each URAM block can read and write a pair of
field values each cycle, that means for example to read out the 16
Ez values needed each cycle, there need to be 8 separate blocks storing Ez
pairs. Since the sweep pattern is completely predictable, it is simple to
alternate them. This means each of the Ez URAMs holds 64x64 = 4096 of these
54 bit words, which is exactly the depth of one URAM block. So if the grid
size were expanded at all, this data would have to overflow onto another
set of URAM or BRAM blocks, and this extra data wouldn't be able to be
packed into another BRAM block alongside the extra data from the other pairs,
since they all need to be read and written simultaneously. So for each of the
48 URAM blocks holding fields and constants, there would need to be a
separate block of memory allocated to the extra values. Since there are 2
18 bit constants for every field value, it is very convenient to fit 4 of
them into the same addresses in other URAM blocks to correspond exactly
with the field values they are used for updating. While the constants do not
need to be written to during the calculation phases, there is no point in
configuring them for two reads since only the 72 bits from each is needed.

+ **The update blocks are square.** I decided almost immediately there needed
to be an even number of fields loaded in on each step, given that once
implementing 16 cells, each pair of the 8 pairs of each field type could
fit exactly in one URAM block, so with an odd number of fields loaded in that
would mean at least one URAM block would only be half utilized. That being
said, a 1x4 update block vs a 2x2 update block both require 4 Ez values, 4
Hy values and 4 Hx values to be read out on each cycle, so there is no
difference in that aspect. I chose 2x2 because it shares 4 field values
between the calculations as opposed to only 3 for 1x4, which seemed more
convenient at the time. However I've come to realize that the two are almost
equivalent, the only differences are that 2x2 requires an additional Hy value
to be held onto between each cycle, while 1x4 requires the shift register
holding the entire row of Hx values to be twice as wide. I force flip flops
for the last stage of the shift register, so the 2x2 method ends up saving
flip flops, particularly when extended to 4x4 vs 1x16 where 4x4 requires 4
Hx values at the output compared to 16 for 1x16. 

