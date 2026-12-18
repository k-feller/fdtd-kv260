"""Double slit: a line source on the left drives a sine wave through a wall with two gaps."""
import numpy as np

from fdtd import FDTD, N

# Number of fraction bits in your fixed-point formats (see fdtd_pkg). Fill these in.
FIELD_FRAC = 25      # 27-bit fields
COEF_FRAC = 16       # 18-bit Ca, Cb, Da, Db
SOURCE_FRAC = 21     # 18-bit source samples: LSB = 2^-25 * 2^4 (shifted left 4 before use)

S = 0.5              # Courant number (2D stability limit is about 0.707)
WAVELENGTH = 20      # cells
AMPLITUDE = 0.05      # 18-bit source at 2^-21 LSB tops out just under 0.0625
STEPS = 400


def fixed(x, frac, width):
    v = np.rint(np.asarray(x, dtype=np.float64) * 2.0 ** frac).astype(np.int64)
    top = 1 << (width - 1)
    v[v == top] = top - 1          # lets exactly +1.0 work in a Q1.x format
    return v                       # anything else out of range is rejected by pack()


def build():
    if None in (FIELD_FRAC, COEF_FRAC, SOURCE_FRAC):
        raise SystemExit("Set FIELD_FRAC, COEF_FRAC and SOURCE_FRAC at the top of scenario.py")

    # arrays are indexed [row (y), column (x)]
    wall = np.zeros((N, N), bool)
    wall[:, 100:103] = True
    for centre in (104, 152):                  # the two slits, 10 cells wide
        wall[centre - 5:centre + 5, 100:103] = False

    source_cells = np.zeros((N, N), np.uint8)
    source_cells[:, 20] = 1

    # Ca = Cb = 0 holds Ez at zero, i.e. a metal wall
    ca = fixed(np.where(wall, 0.0, 1.0), COEF_FRAC, 18)
    cb = fixed(np.where(wall, 0.0, S), COEF_FRAC, 18)
    da = fixed(np.ones((N, N)), COEF_FRAC, 18)
    db = fixed(np.full((N, N), S), COEF_FRAC, 18)

    n = np.arange(STEPS)
    period = WAVELENGTH / S                    # in time steps
    ramp = np.minimum(n / (2 * period), 1.0)   # ease in to avoid a sharp front
    wave = fixed(AMPLITUDE * ramp * np.sin(2 * np.pi * n / period), SOURCE_FRAC, 18)

    off = np.zeros((N, N), np.uint8)
    silent = np.zeros(1, np.int64)
    zero = np.zeros((N, N), np.int64)
    arrays = dict(ez=zero, hx=zero, hy=zero,
                  ca_ez=ca, cb_ez=cb, da_hx=da, db_hx=db, da_hy=da, db_hy=db,
                  sources=[wave, silent, silent, silent],
                  masks=[source_cells, off, off, off])
    return arrays, wall, source_cells


def main(bitfile="fdtd.bit", results="results.npz"):
    arrays, wall, source_cells = build()
    sim = FDTD(bitfile)
    sim.load_pml(*[np.zeros(N, np.int64)] * 8)     # PML off: the outer edges reflect
    sim.write(**arrays)
    sim.run(STEPS)
    ez, _, _ = sim.read()

    scale = 2.0 ** -FIELD_FRAC
    np.savez(results, ez_start=arrays["ez"] * scale, ez_end=ez * scale,
             wall=wall, source=source_cells, steps=STEPS)
    print(f"saved {results}")


if __name__ == "__main__":
    main()