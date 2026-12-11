"""Rebuild a full field grid from the banked .mem files and plot initial / final / difference.

usage:  python plot_fields.py ez
        python plot_fields.py hx --dir path/to/mem/files

Expects  {name}_field_{bank}.mem         (initial, written by pack_fields)
         {name}_field_result_{bank}.mem  (written by the testbench)
Bank numbering follows pack_fields: y*4+x for Ez/Hy (8 banks), y*2+x for Hx (8 banks).
"""
import argparse
import os
import numpy as np

N = 256
W = 27        # field word width
FRAC = 25     # field fractional bits


def read_words(path):
    """Low 54 bits of each line (the two 27-bit fields) as int64.

    Works for 72-bit lines (leading 18-bit constant is ignored) and 54-bit lines.
    """
    words = []
    with open(path) as fh:
        for n, line in enumerate(fh, 1):
            s = line.strip().replace("_", "")
            if not s:
                continue
            try:
                words.append(int(s[-2 * W:], 2))
            except ValueError:
                raise ValueError(f"{path}, line {n}: non-binary characters: {line.strip()!r}")
    return np.array(words, dtype=np.int64)


def to_signed(v):
    return np.where(v >= (1 << (W - 1)), v - (1 << W), v)


def bank_layout(horizontal):
    """(bank number, slices of the first field in the word, slices of the second)."""
    S = slice
    if horizontal:   # Hx: pair is left/right, 4 row phases x 2 column-pair phases
        return [(y * 2 + x, (S(y, None, 4), S(x * 2, None, 4)), (S(y, None, 4), S(x * 2 + 1, None, 4)))
                for y in range(4) for x in range(2)]
    # Ez / Hy: pair is up/down
    return [(y * 4 + x, (S(y * 2, None, 4), S(x, None, 4)), (S(y * 2 + 1, None, 4), S(x, None, 4)))
            for y in range(2) for x in range(4)]


def read_grid(prefix, tag, horizontal):
    """Raw int64 (N, N) grid from files '{prefix}_{tag}_{bank}.mem'."""
    grid = np.zeros((N, N), dtype=np.int64)
    mask = (1 << W) - 1
    for k, first, second in bank_layout(horizontal):
        path = f"{prefix}_{tag}_{k}.mem"
        w = read_words(path)
        shape = grid[first].shape
        if w.size != shape[0] * shape[1]:
            raise ValueError(f"{path}: expected {shape[0] * shape[1]} words, found {w.size}")
        grid[first] = to_signed((w >> W) & mask).reshape(shape)
        grid[second] = to_signed(w & mask).reshape(shape)
    return grid


def main():
    import matplotlib.pyplot as plt

    ap = argparse.ArgumentParser()
    ap.add_argument("name", choices=["ez", "hx", "hy"])
    ap.add_argument("--dir", default="mem//")
    args = ap.parse_args()

    horizontal = args.name == "hx"
    prefix = os.path.join(args.dir, args.name)

    init_raw = read_grid(prefix, "ref_field", horizontal)
    final_raw = read_grid(prefix, "field_result", horizontal)
    diff_raw = final_raw - init_raw          # exact integer difference, signed

    init, final, diff = (a / 2**FRAC for a in (init_raw, final_raw, diff_raw))

    fig, axes = plt.subplots(1, 3, figsize=(12, 4))
    for ax, data, title in ((axes[0], init, "Python Reference"), (axes[1], final, "RTL Sim")):
        im = ax.imshow(data, cmap="viridis", origin="lower")
        fig.colorbar(im, ax=ax)
        ax.set_title(f"{args.name.upper()} {title.lower()}")

    lim = max(np.abs(diff).max(), 1e-12)     # symmetric so zero is the colormap center
    im = axes[2].imshow(diff, cmap="RdBu_r", origin="lower", vmin=-lim, vmax=lim)
    fig.colorbar(im, ax=axes[2])
    axes[2].set_title(f"{args.name.upper()} difference")

    for ax in axes:
        ax.set_xlabel("column")
        ax.set_ylabel("row")
    fig.tight_layout()
    plt.show()


if __name__ == "__main__":
    main()
