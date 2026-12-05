"""
Load the init .mem files, plot the fields, run, and plot the fields again.
Needs fdtd_board.py (same folder) and matplotlib.

In a notebook on the board:

    from pynq import Overlay
    ol = Overlay("design_1_wrapper.bit")
    import fdtd_board as fb, fdtd_plot as fp
    board = fb.FdtdBoard(ol.fdtd_ctrl_0)

    before, after = fp.run_and_plot(board, steps=15)

Returns the two sets of field arrays (floats, 256 x 256) so you can keep working
with them.  The 257th row of Hx / column of Hy is not stored in the URAMs
(math_test.py trims it), so every grid here is 256 x 256.
"""
import time
import numpy as np
import matplotlib.pyplot as plt
import fdtd_board as fb

NX = NY = 256
HALF = 128
FRAC = 25                      # field format: 27-bit signed, 25 fractional bits
MASK27 = (1 << 27) - 1

# field name -> the two URAM selects that hold it
SELECTS = {"ez": (0, 1), "hy": (2, 3), "hx": (4, 5)}


def _signed27(v):
    return np.where(v & (1 << 26), v - (1 << 27), v)


def _halves(words):
    """List of 72-bit words -> (value in bits 53:27, value in bits 26:0), each
    as a signed-integer (128, 128) array.  Address = row * 128 + col."""
    w = np.array([x & ((1 << 54) - 1) for x in words], dtype=np.int64)
    hi = _signed27((w >> 27) & MASK27).reshape(HALF, HALF)
    lo = _signed27(w & MASK27).reshape(HALF, HALF)
    return hi, lo


def assemble_column_split(left_words, right_words):
    """Ez and Hy: the left URAM holds even columns, the right URAM odd columns;
    each word is (upper row << 27) | lower row."""
    tl, bl = _halves(left_words)
    tr, br = _halves(right_words)
    g = np.zeros((NX, NY))
    g[0::2, 0::2] = tl
    g[1::2, 0::2] = bl
    g[0::2, 1::2] = tr
    g[1::2, 1::2] = br
    return g / 2 ** FRAC


def assemble_row_split(top_words, bot_words):
    """Hx: the top URAM holds even rows, the bottom URAM odd rows;
    each word is (left column << 27) | right column."""
    lt, rt = _halves(top_words)
    lb, rb = _halves(bot_words)
    g = np.zeros((NX, NY))
    g[0::2, 0::2] = lt
    g[0::2, 1::2] = rt
    g[1::2, 0::2] = lb
    g[1::2, 1::2] = rb
    return g / 2 ** FRAC


def read_fields(board, which=("ez", "hx", "hy")):
    """Read the chosen fields back from the FPGA as float grids."""
    out = {}
    for name in which:
        a, b = SELECTS[name]
        t0 = time.time()
        wa, wb = board.read_all(a), board.read_all(b)
        out[name] = (assemble_row_split(wa, wb) if name == "hx"
                     else assemble_column_split(wa, wb))
        print(f"read {name} ({time.time() - t0:.1f}s)")
    return out


def plot_fields(fields, title=""):
    n = len(fields)
    fig, axes = plt.subplots(1, n, figsize=(5.5 * n, 5), squeeze=False)
    for ax, (name, grid) in zip(axes[0], fields.items()):
        vmin, vmax = float(grid.min()), float(grid.max())
        if vmin == vmax:                       # e.g. an all-zero field
            vmin, vmax = vmin - 1e-9, vmax + 1e-9
        im = ax.imshow(grid, cmap="viridis", origin="lower", vmin=vmin, vmax=vmax)
        fig.colorbar(im, ax=ax, fraction=0.046, pad=0.04)
        ax.set_title(f"{name.capitalize()}   (min {grid.min():.3g}, max {grid.max():.3g})")
        ax.set_xlabel("X Index")
        ax.set_ylabel("Y Index")
    if title:
        fig.suptitle(title)
    fig.tight_layout()
    plt.show()
    return fig


def run_and_plot(board, steps=15, folder=".", which=("ez", "hx", "hy"), load=True):
    """Load init files, plot, run `steps` steps, plot again.  Returns (before, after)."""
    if load:
        board.load_all(folder)
    before = read_fields(board, which)
    plot_fields(before, "Before run (as loaded)")

    print(f"running {steps} steps ...")
    secs = board.run(steps)
    print(f"done in {secs:.3f}s")

    after = read_fields(board, which)
    plot_fields(after, f"After {steps} steps")
    return before, after
