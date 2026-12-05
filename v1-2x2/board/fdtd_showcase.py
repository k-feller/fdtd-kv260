"""
Two-panel showcase of an FDTD run: Ez at t = 0 vs Ez after N steps.

On the board, after run_and_plot (math_test.py must have been run once so that
structure_eps.npy exists next to this file):

    before, after = fp.run_and_plot(board, steps=10000)
    import fdtd_showcase as fs
    fs.save_results(before, after, steps=10000)   # keep the data
    fs.showcase(before, after, steps=10000)       # makes ring_resonator_showcase.png

Off the board (any laptop with numpy + matplotlib):
    before, after, steps = fs.load_results()
    fs.showcase(before, after, steps)
"""
import os
import numpy as np
import matplotlib.pyplot as plt


def save_results(before, after, steps, path="fdtd_results.npz"):
    np.savez(path, steps=steps,
             **{f"before_{k}": v for k, v in before.items()},
             **{f"after_{k}": v for k, v in after.items()})
    print(f"saved {path}")


def load_results(path="fdtd_results.npz"):
    d = np.load(path)
    before = {k[7:]: d[k] for k in d.files if k.startswith("before_")}
    after = {k[6:]: d[k] for k in d.files if k.startswith("after_")}
    return before, after, int(d["steps"])


def _ring_energy_fraction(ez, mask, pad=0):
    """Fraction of sum(Ez^2) in cells strictly inside the dielectric
    (pad > 0 would also count that many cells of evanescent tail outside it)."""
    m = mask.copy()
    for _ in range(pad):                       # cheap binary dilation
        m = m | np.roll(m, 1, 0) | np.roll(m, -1, 0) | np.roll(m, 1, 1) | np.roll(m, -1, 1)
    tot = (ez ** 2).sum()
    return float((ez[m] ** 2).sum() / tot) if tot > 0 else float("nan")


def showcase(before, after, steps, eps_path="structure_eps.npy",
             save="ring_resonator_showcase.png", show=True):
    """Left: Ez initial condition.  Right: Ez after `steps`.
    Each panel has its own symmetric color scale (the field spreads out and
    weakens as the pulse disperses around the ring, so a shared scale would
    wash the right panel out).  The black outline is the dielectric."""
    ez0, ez1 = before["ez"], after["ez"]
    eps = np.load(eps_path) if os.path.exists(eps_path) else None
    mask = (eps > 1.5) if eps is not None else None

    fig, axes = plt.subplots(1, 2, figsize=(12, 5.6), constrained_layout=True)
    panels = [(ez0, "Initial condition (t = 0)"),
              (ez1, f"After {steps:,} time steps")]
    for ax, (grid, title) in zip(axes, panels):
        lim = float(np.abs(grid).max()) or 1e-9
        im = ax.imshow(grid, cmap="RdBu_r", origin="lower", vmin=-lim, vmax=lim)
        if mask is not None:
            ax.contour(mask.astype(float), levels=[0.5], colors="k",
                       linewidths=0.8, alpha=0.55)
        ax.set_title(title, fontsize=12)
        ax.set_xlabel("X index (cells)")
        fig.colorbar(im, ax=ax, fraction=0.046, pad=0.03).set_label("Ez (normalized)")
    axes[0].set_ylabel("Y index (cells)")
    fig.suptitle("FPGA FDTD: pulse circulating in a dielectric ring resonator", fontsize=14)

    if mask is not None:
        f0 = _ring_energy_fraction(ez0, mask)
        f1 = _ring_energy_fraction(ez1, mask)
        fig.text(0.5, -0.02,
                 f"Ez energy inside the ring: {f0:.0%} at t = 0, {f1:.0%} after {steps:,} steps ",
                 ha="center", fontsize=10)
    if save:
        fig.savefig(save, dpi=200, bbox_inches="tight")
        print(f"saved {save}")
    if show:
        plt.show()
    return fig