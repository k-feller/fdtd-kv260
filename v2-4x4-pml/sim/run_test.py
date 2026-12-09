import sys
import numpy as np
from scenario import build, FF
from reference_sim import simulate

steps = int(sys.argv[1]) if len(sys.argv) > 1 else 300

s = build()
for name, arr in s.items():
    assert arr.dtype == np.int64, name

ez, hx, hy = simulate(**s, num_steps=steps)

lim = 1 << 26   # 27-bit signed range is [-2^26, 2^26 - 1]
for name, arr in (("ez", ez), ("hx", hx), ("hy", hy)):
    assert np.abs(arr).max() < lim, f"{name} overflowed the 27-bit range"

peak0 = np.abs(s["ez"]).max() / 2**FF
peak = np.abs(ez).max() / 2**FF
print(f"{steps} steps: peak |Ez| {peak0:.6f} -> {peak:.3e}  ({peak / peak0:.2e} of initial)")

try:
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots()
    im = ax.imshow(ez / 2**FF, cmap="viridis", origin="lower")
    fig.colorbar(im, ax=ax, label="Ez")
    ax.set_title(f"Ez after {steps} steps")
    plt.show()
except ImportError:
    pass
