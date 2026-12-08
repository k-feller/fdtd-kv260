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

+ **Why 256x256?** There are two main reasons, first of which is that each URAM
block holds exactly 4096 72 bit values, so when the values on the grid are split
into groups of 8, each containing a pair of values, that means one set of data
fits perfectly into that URAM. That does mean of course that there cannot truly
be a 257th row of Hx or 257th column of Hy values stored in URAM, more on that
later. So, efficiently allocating memory plays a role (100% utilization of the 24
URAM blocks holding constants, and 54/72 = 75% for the 24 holding fields).
The other reason is that its much more convenient for a lot of control signals,
wrapping around for addresses and other values, for instance the psi index
value can directly be mapped to certain bits of the address, which wouldn't be
possible with a non power of two array size. *Edit: as detailed below, now all*
*URAMs allocated are 100% utilized, an 18 bit constant is fit into each of the*
*24 field constant URAMs alongside the pair of fields, and the other sets of 3*
*constants are now packed into 18 instead of the previous 24 URAMs.*

+ **Fitting extra constant into field URAMs**
Justifying my decisions above got me thinking about this again, I previously
had thought about cramming a constant into the extra 18 bits, but dismissed it
since it seemed like dealing with the other 3 18 bit values wouldn't work out,
but given that the offset addresses are only for H fields during E cycle (when
not being written to), the addresses all match up, there isn't a
reason why the sets of 3 constants can't be fit into 18 URAMs and still line up.
In terms of logic costs, it adds a set of 18 bit wide shift registers of depth
LAT_TOTAL-LAT_URAM for each field URAM block, which is minor.
The field_store RTL will be more complicated to write this way, but the logic
should be roughly equivalent. Need to be very careful, add check on extra
constant staying the same during sim. In short, this frees up an extra 6
URAM blocks, which I don't have a need for currently but when adding different
source injection methods or perhaps coming up with a way to stream data out
while the calculations are running, it may be useful at some point.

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

