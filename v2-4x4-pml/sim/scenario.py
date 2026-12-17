import numpy as np

N = 256
PML = 16          # E cells thick on each side (H edges with nonzero a/b: PML - 1 = 15)
S = 0.7           # Courant number (stability limit is 1/sqrt(2) = 0.7071)

FF = 25           # field fractional bits (27-bit words)
CF = 16           # ca/cb/da/db fractional bits (18-bit words)
AF = 17           # a/b fractional bits (18-bit words)

SRC_SHIFT = 4     # RTL adds (source << SRC_SHIFT) to Ez
SRC_LEN = 4096    # waveform memory depth (18-bit words)


def to_raw(x, frac, bits):
    lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    return np.clip(np.rint(np.asarray(x) * 2.0**frac), lo, hi).astype(np.int64)


# ---------------------------------------------------------------- PML profiles
def profile(depth, m=3, alpha_max=0.05):
    """depth = distance into the PML in cells (<= 0 means not in PML) -> float a, b.

    CPML with kappa = 1, everything in per-step units (sigma*dt/eps0):
        b = exp(-(sigma + alpha)),  a = sigma / (sigma + alpha) * (b - 1)
    sigma is polynomially graded, alpha is graded the opposite way.
    """
    sigma_max = 0.8 * (m + 1) * S
    d = np.clip(depth / PML, 0.0, 1.0)
    sigma = sigma_max * d**m
    alpha = alpha_max * (1.0 - d)
    b = np.exp(-(sigma + alpha))
    a = sigma / (sigma + alpha) * (b - 1.0)
    inside = depth > 0
    return np.where(inside, a, 0.0), np.where(inside, b, 0.0)


def depth_E(n):
    """Ez cell centers sit at i + 0.5, PML interface at PML and n - PML."""
    i = np.arange(n) + 0.5
    return np.maximum(PML - i, i - (n - PML))


def depth_H(n):
    """H edges sit at integer j, shape (n + 1,). Outer edges forced to a = b = 0."""
    j = np.arange(n + 1)
    d = np.maximum(PML - j, j - (n - PML)).astype(float)
    d[0] = d[-1] = 0.0
    return d


# ---------------------------------------------------------------- sources
def pack_sources(masks, waves, recur):
    """4 masks (N, N) of 0/1, 4 raw 18-bit waveforms, 4 bools -> dict keyed like simulate()"""
    out = {}
    for name, m, w, r in zip("abcd", masks, waves, recur):
        out[f"mask_{name}"] = np.asarray(m, dtype=np.int64)
        out[f"source_{name}"] = np.asarray(w, dtype=np.int64)
        out[f"source_{name}_recur"] = bool(r)
    return out


def demo_sources():
    """point sine, line pulse, point pulse, and one unused slot"""
    t = np.arange(SRC_LEN)
    masks = np.zeros((4, N, N), dtype=np.int64)
    masks[0, N // 2, 64] = 1            # point, [row, col]
    masks[1, :, PML + 4] = 1            # vertical line, runs through the y PMLs
    masks[2, 190, 190] = 1              # point

    # amplitudes are per-step Ez increments; 18 bits << 4 limits them to +-1/16
    ramp = np.clip(t / 100.0, 0.0, 1.0)
    sine = 0.02 * np.sin(2 * np.pi * 146 * t / SRC_LEN)     # whole cycles, loops cleanly
    line = 0.03 * np.exp(-((t - 100) / 30.0) ** 2 / 2) * np.sin(2 * np.pi * (t - 100) / 28.0)
    point = 0.04 * np.exp(-((t - 200) / 20.0) ** 2 / 2) * np.sin(2 * np.pi * (t - 200) / 20.0)

    # the ramp would replay on every loop, so only use it for runs within SRC_LEN
    waves = [to_raw(w, FF - SRC_SHIFT, 18) for w in (ramp * sine, line, point, 0 * t)]
    return pack_sources(masks, waves, [False, False, False, False])


def random_sources(rng, mask_density):
    lo, hi = -(1 << 17), 1 << 17
    masks = (rng.random((4, N, N)) < mask_density).astype(np.int64)
    waves = rng.integers(lo, hi, (4, SRC_LEN))
    recur = rng.integers(0, 2, 4)
    return pack_sources(masks, waves, recur)


# ---------------------------------------------------------------- scenario
def build(amp=0.5, pulse_sigma=3.0, eps_block=4.0):
    # x = columns (axis 1), y = rows (axis 0)
    ax_E, bx_E = profile(depth_E(N))
    ay_E, by_E = profile(depth_E(N))
    ax_H, bx_H = profile(depth_H(N))     # (N+1,)
    ay_H, by_H = profile(depth_H(N))

    # E-side psi constants: (N, N). x-PML varies along columns, y-PML along rows
    ez_x_a = np.broadcast_to(ax_E[None, :], (N, N))
    ez_x_b = np.broadcast_to(bx_E[None, :], (N, N))
    ez_y_a = np.broadcast_to(ay_E[:, None], (N, N))
    ez_y_b = np.broadcast_to(by_E[:, None], (N, N))

    # H-side psi constants. Hy (N, N+1) is on column edges, Hx (N+1, N) on row edges
    hy_a = np.broadcast_to(ax_H[None, :], (N, N + 1))
    hy_b = np.broadcast_to(bx_H[None, :], (N, N + 1))
    hx_a = np.broadcast_to(ay_H[:, None], (N + 1, N))
    hx_b = np.broadcast_to(by_H[:, None], (N + 1, N))

    # update coefficients (free space, lossless; PML does not change these with kappa = 1)
    ez_ca = np.ones((N, N))
    ez_cb = np.full((N, N), S)
    ez_cb[105:152, 105:152] = S / eps_block

    hx_da = np.zeros((N + 1, N)); hx_da[1:N, :] = 1.0
    hx_db = np.zeros((N + 1, N)); hx_db[1:N, :] = S
    hy_da = np.zeros((N, N + 1)); hy_da[:, 1:N] = 1.0
    hy_db = np.zeros((N, N + 1)); hy_db[:, 1:N] = S

    # initial fields
    c = N // 2
    y, x = np.ogrid[:N, :N]
    ez = amp * np.exp(-((x - c) ** 2 + (y - c) ** 2) / (2.0 * pulse_sigma**2))
    hx = np.zeros((N + 1, N))
    hy = np.zeros((N, N + 1))

    f = lambda arr: to_raw(arr, FF, 27)
    k = lambda arr: to_raw(arr, CF, 18)
    p = lambda arr: to_raw(arr, AF, 18)

    return dict(
        ez=f(ez), hx=f(hx), hy=f(hy),
        ez_ca=k(ez_ca), ez_cb=k(ez_cb),
        hx_da=k(hx_da), hx_db=k(hx_db), hy_da=k(hy_da), hy_db=k(hy_db),
        ez_x_a=p(ez_x_a), ez_x_b=p(ez_x_b), ez_y_a=p(ez_y_a), ez_y_b=p(ez_y_b),
        hx_a=p(hx_a), hx_b=p(hx_b), hy_a=p(hy_a), hy_b=p(hy_b),
        **demo_sources(),
    )


# ---------------------------------------------------------------- random scenario
def build_random(seed=0, field_amp=0.02, coef_amp=1.0, psi_coef_amp=0.9,
                 mask_density=0.25):
    """Random fields and coefficients everywhere, for bit-exact RTL vs reference comparison.

    Physical stability is irrelevant here, both sides just need to compute the same integers,
    so the only goal is to stay out of 27-bit overflow (run_test.py asserts on that).
    Raise/lower field_amp if it overflows or if you want more of the word width exercised.

    Constraints that keep the reference and the RTL doing the same thing:
      - outer H edges (hx rows 0 and N, hy columns 0 and N) are zero in both field and da/db,
        since the reference never updates them
      - a/b are 1D profiles (one value per row or column index), nonzero only in the PML band,
        because pml_store holds psi only there and pack_pml_consts stores one value per index.
        E side: indices 0..15 and 240..255. H side: 1..15 and 241..255 (edges forced to 0)
      - |b| < 1 so psi stays bounded
    """
    rng = np.random.default_rng(seed)
    u = lambda amp, shape: rng.uniform(-amp, amp, shape)

    # fields, outer H edges zeroed
    ez = u(field_amp, (N, N))
    hx = u(field_amp, (N + 1, N)); hx[0, :] = 0.0; hx[N, :] = 0.0
    hy = u(field_amp, (N, N + 1)); hy[:, 0] = 0.0; hy[:, N] = 0.0

    # update coefficients, random sign, full resolution so rounding / ties get exercised
    ez_ca = u(coef_amp, (N, N))
    ez_cb = u(S * coef_amp, (N, N))

    hx_da = np.zeros((N + 1, N)); hx_da[1:N, :] = u(coef_amp, (N - 1, N))
    hx_db = np.zeros((N + 1, N)); hx_db[1:N, :] = u(S * coef_amp, (N - 1, N))
    hy_da = np.zeros((N, N + 1)); hy_da[:, 1:N] = u(coef_amp, (N, N - 1))
    hy_db = np.zeros((N, N + 1)); hy_db[:, 1:N] = u(S * coef_amp, (N, N - 1))

    # random psi profiles, nonzero only in the PML band
    def rand_profile(n_entries, band):
        a = np.zeros(n_entries); b = np.zeros(n_entries)
        a[band] = u(psi_coef_amp, band.size)
        b[band] = u(psi_coef_amp, band.size)
        return a, b

    band_E = np.r_[0:PML, N - PML:N]
    band_H = np.r_[1:PML, N - PML + 1:N]

    # x-type profiles vary along columns, y-type along rows (same as build())
    ax_E, bx_E = rand_profile(N, band_E)
    ay_E, by_E = rand_profile(N, band_E)
    ax_H, bx_H = rand_profile(N + 1, band_H)
    ay_H, by_H = rand_profile(N + 1, band_H)

    ez_x_a = np.broadcast_to(ax_E[None, :], (N, N))
    ez_x_b = np.broadcast_to(bx_E[None, :], (N, N))
    ez_y_a = np.broadcast_to(ay_E[:, None], (N, N))
    ez_y_b = np.broadcast_to(by_E[:, None], (N, N))
    hy_a = np.broadcast_to(ax_H[None, :], (N, N + 1))
    hy_b = np.broadcast_to(bx_H[None, :], (N, N + 1))
    hx_a = np.broadcast_to(ay_H[:, None], (N + 1, N))
    hx_b = np.broadcast_to(by_H[:, None], (N + 1, N))

    f = lambda arr: to_raw(arr, FF, 27)
    k = lambda arr: to_raw(arr, CF, 18)
    p = lambda arr: to_raw(arr, AF, 18)

    return dict(
        ez=f(ez), hx=f(hx), hy=f(hy),
        ez_ca=k(ez_ca), ez_cb=k(ez_cb),
        hx_da=k(hx_da), hx_db=k(hx_db), hy_da=k(hy_da), hy_db=k(hy_db),
        ez_x_a=p(ez_x_a), ez_x_b=p(ez_x_b), ez_y_a=p(ez_y_a), ez_y_b=p(ez_y_b),
        hx_a=p(hx_a), hx_b=p(hx_b), hy_a=p(hy_a), hy_b=p(hy_b),
        **random_sources(rng, mask_density),
    )