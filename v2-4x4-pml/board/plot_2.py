"""Plot the starting Ez next to the resulting Ez and save it as a PNG."""
import matplotlib
matplotlib.use("Agg")              # no display on the board
import matplotlib.pyplot as plt
import numpy as np


def main(results="results.npz", image="results.png"):
    d = np.load(results)
    n = d["eps"].shape[0]
    pml = int(d["pml"])
    limit = np.percentile(np.abs(d["ez_end"]), 99.5) or 1.0
    source = np.ma.masked_where(d["source"] == 0, np.ones(d["source"].shape))

    fig, axes = plt.subplots(1, 2, figsize=(12, 5.5), constrained_layout=True)
    for ax, key, title in zip(axes, ("ez_start", "ez_end"),
                              ("Start", f"After {int(d['steps'])} steps")):
        im = ax.imshow(d[key], cmap="RdBu_r", vmin=-limit, vmax=limit)
        ax.imshow(source, cmap="Greens", vmin=0, vmax=1.5)
        ax.contour(d["eps"], levels=[(d["eps"].min() + d["eps"].max()) / 2],
                   colors="k", linewidths=0.6)
        ax.axhline(pml, color="gray", ls=":", lw=0.8)       # PML inner edges
        ax.axhline(n - 1 - pml, color="gray", ls=":", lw=0.8)
        ax.axvline(pml, color="gray", ls=":", lw=0.8)
        ax.axvline(n - 1 - pml, color="gray", ls=":", lw=0.8)
        ax.set(title=f"Ez: {title}", xlabel="x (cell)", ylabel="y (cell)")
    fig.colorbar(im, ax=axes, shrink=0.8)
    fig.savefig(image, dpi=130)
    print(f"saved {image}")


if __name__ == "__main__":
    main()
