import sys
import numpy as np
from scenario import build, build_random, FF
from reference_sim import simulate
from mem_layout import pack_fields, pack_pml_consts, pack_sources

steps = int(sys.argv[1]) if len(sys.argv) > 1 else 300

s = build()
#s = build_random(15)
#for name, arr in s.items():
#    assert arr.dtype == np.int64, name
    
pack_fields("ez", s["ez"], s["ez_ca"], s["ez_cb"])
pack_fields("hy", s["hy"][:, :256], s["hy_da"][:, :256], s["hy_db"][:, :256])
pack_fields("hx", s["hx"][:256, :], s["hx_da"][:256, :], s["hx_db"][:256, :], horizontal=True)
pack_pml_consts(s["ez_x_a"], s["ez_x_b"], s["ez_y_a"], s["ez_y_b"], s["hx_a"], s["hx_b"], s["hy_a"], s["hy_b"])
pack_sources(s["mask_a"], s["mask_b"], s["mask_c"], s["mask_d"], s["source_a"],
            s["source_b"], s["source_c"], s["source_d"])

ez, hx, hy = simulate(**s, num_steps=steps)

pack_fields("ez_ref", ez, s["ez_ca"], s["ez_cb"], include_coef = False)
pack_fields("hy_ref", hy[:, :256], s["hy_da"][:, :256], s["hy_db"][:, :256], include_coef = False)
pack_fields("hx_ref", hx[:256, :], s["hx_da"][:256, :], s["hx_db"][:256, :], horizontal=True, include_coef = False)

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
