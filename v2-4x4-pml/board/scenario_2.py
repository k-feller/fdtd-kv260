"""One-way beam through a dielectric cylinder lens, with PML on all four edges.

* Two Ez line sources 5 cells apart (lambda/4), the second delayed by 10 steps (T/4).
  Their waves add going right and cancel going left, so the beam is one-directional.
* Spatial taper: each source line uses two source channels (p, q) so the aperture has
  three amplitude levels (0.4, 0.6, 1.0) instead of a hard edge.
* The lens is a cylinder of relative permittivity 3, a Cb coefficient of S/3 inside it.
* CPML: kappa = 1, alpha = 0, polynomial grading, a = b - 1.
"""
import numpy as np

from fdtd import FDTD, N

FIELD_FRAC = 25      # 27-bit fields
COEF_FRAC = 16       # 18-bit Ca, Cb, Da, Db
PML_FRAC = 17        # 18-bit PML a, b
SOURCE_FRAC = 21     # 18-bit source samples: LSB = 2^-25 * 2^4

S = 0.5              # Courant number (2D stability limit is about 0.707)
WAVELENGTH = 20      # cells; the quarter-wave source spacing and delay assume this
AMPLITUDE = 0.02     # per-cell source strength; the beam comes out around 2x S^-1 of this
STEPS = 3500         # must stay below 4096 (source memory depth)

PML_CELLS = 16
PML_ORDER = 3
PML_SCALE = 1.0      # 1.0 = textbook "optimal" sigma_max; raise a bit for more absorption

LENS_CENTRE = (128, 150)   # (row, col)
LENS_RADIUS = 48
LENS_EPS = 3.0
SRC_COL = 40               # first source line; the second is 5 columns to the right
BEAM_LEVELS = ((52, 1.0), (68, 0.6), (84, 0.4))   # (half-width in rows, relative amplitude)

BLOB_AMP, BLOB_SIGMA, BLOB_CENTRE = 0.05, 6.0, (50, 90)   # initial Ez pulse (leaves via PML)


def fixed(x, frac, width):
    v = np.rint(np.asarray(x, dtype=np.float64) * 2.0 ** frac).astype(np.int64)
    top = 1 << (width - 1)
    v[v == top] = top - 1          # lets exactly +1.0 work in a Q1.x format
    return v                       # anything else out of range is rejected by pack()


def pml_profile(offset):
    """(a, b) for 256 positions x = i + offset, same profile for rows and columns."""
    x = np.arange(N) + offset
    depth = np.maximum(PML_CELLS - x, 0) + np.maximum(x - (N - 1 - PML_CELLS), 0)
    rho = np.minimum(depth / PML_CELLS, 1.0)
    sigma_dt = PML_SCALE * 0.8 * (PML_ORDER + 1) * S * rho ** PML_ORDER   # sigma*dt/eps0
    b = np.exp(-sigma_dt)
    return b - 1.0, b


def build():
    rows, cols = np.mgrid[0:N, 0:N]
    lens = (rows - LENS_CENTRE[0]) ** 2 + (cols - LENS_CENTRE[1]) ** 2 <= LENS_RADIUS ** 2
    eps = np.where(lens, LENS_EPS, 1.0)

    ca = fixed(np.ones((N, N)), COEF_FRAC, 18)
    cb = fixed(S / eps, COEF_FRAC, 18)
    da = fixed(np.ones((N, N)), COEF_FRAC, 18)
    db = fixed(np.full((N, N), S), COEF_FRAC, 18)

    # Initial Ez blob
    r2 = (rows - BLOB_CENTRE[0]) ** 2 + (cols - BLOB_CENTRE[1]) ** 2
    ez0 = fixed(BLOB_AMP * np.exp(-r2 / (2 * BLOB_SIGMA ** 2)), FIELD_FRAC, 27)
    zero = np.zeros((N, N), np.int64)

    # Sources. Channels: a = p, b = q (first line); c = p delayed, d = q delayed (second line).
    # Within a line a cell selects p only, q only, or both, giving amplitude 0.6, 0.4 or 1.0.
    n = np.arange(STEPS)
    period = WAVELENGTH / S
    delay = int(round(period / 4))
    quarter_cells = WAVELENGTH // 4

    def wave(level, lag):
        t = n - lag
        ramp = np.clip(t / (2 * period), 0.0, 1.0)
        return fixed(AMPLITUDE * level * ramp * np.sin(2 * np.pi * t / period), SOURCE_FRAC, 18)

    p, q = 0.6, 0.4
    sources = [wave(p, 0), wave(q, 0), wave(p, delay), wave(q, delay)]

    use_p = np.zeros(N, bool)
    use_q = np.zeros(N, bool)
    dist = np.abs(np.arange(N) - LENS_CENTRE[0])
    inner, mid, outer = (w for w, _ in BEAM_LEVELS)
    use_p[dist <= mid] = True              # 0.6 from the middle band ...
    use_q[(dist <= inner) | ((dist > mid) & (dist <= outer))] = True   # ... plus 0.4 in centre and outer edge
    masks = [np.zeros((N, N), np.uint8) for _ in range(4)]
    for first, (mp, mq) in ((SRC_COL, (0, 1)), (SRC_COL + quarter_cells, (2, 3))):
        masks[mp][:, first] = use_p
        masks[mq][:, first] = use_q

    arrays = dict(ez=ez0, hx=zero, hy=zero,
                  ca_ez=ca, cb_ez=cb, da_hx=da, db_hx=db, da_hy=da, db_hy=db,
                  sources=sources, masks=masks)

    a_e, b_e = pml_profile(0.0)    # Ez sits on integer positions
    a_h, b_h = pml_profile(0.5)    # Hx and Hy sit half a cell over
    pml = [fixed(v, PML_FRAC, 18) for v in (a_e, b_e, a_e, b_e, a_h, b_h, a_h, b_h)]
    # order: ez_x a, b, ez_y a, b, hx a, b, hy a, b

    overlay = dict(eps=eps, source=np.maximum.reduce(masks))
    return arrays, pml, overlay


def main(bitfile="fdtd.bit", results="results.npz"):
    arrays, pml, overlay = build()
    sim = FDTD(bitfile)
    sim.load_pml(*pml)
    sim.write(**arrays)
    sim.run(STEPS)
    ez, _, _ = sim.read()
    sim.print_times()

    scale = 2.0 ** -FIELD_FRAC
    np.savez(results, ez_start=arrays["ez"] * scale, ez_end=ez * scale,
             steps=STEPS, pml=PML_CELLS, **overlay)
    print(f"saved {results}")


if __name__ == "__main__":
    main()
