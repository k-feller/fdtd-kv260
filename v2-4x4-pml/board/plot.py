"""Plot the starting Ez next to the resulting Ez and save it as a PNG."""
import matplotlib
matplotlib.use("Agg")              # no display on the board
import matplotlib.pyplot as plt
import numpy as np


def main(results="results.npz", image="results.png"):
    d = np.load(results)
    limit = np.percentile(np.abs(d["ez_end"]), 99) or 1.0
    wall = np.ma.masked_where(~d["wall"], np.ones(d["wall"].shape))
    source = np.ma.masked_where(d["source"] == 0, np.ones(d["source"].shape))

    fig, axes = plt.subplots(1, 2, figsize=(11, 5), constrained_layout=True)
    for ax, key, title in zip(axes, ("ez_start", "ez_end"),
                              ("Start", f"After {int(d['steps'])} steps")):
        im = ax.imshow(d[key], cmap="RdBu_r", vmin=-limit, vmax=limit)
        ax.imshow(wall, cmap="gray", vmin=0, vmax=2)
        ax.imshow(source, cmap="Greens", vmin=0, vmax=1)
        ax.set(title=f"Ez: {title}", xlabel="x (cell)", ylabel="y (cell)")
    fig.colorbar(im, ax=axes, shrink=0.8)
    fig.savefig(image, dpi=130)
    print(f"saved {image}")


if __name__ == "__main__":
    main()
