import numpy as np

N = 256
PML = 16          # E cells thick on each side (H edges with nonzero a/b: PML - 1 = 15)
S = 0.7           # Courant number (stability limit is 1/sqrt(2) = 0.7071)

FF = 25           # field fractional bits (27-bit words)
CF = 16           # ca/cb/da/db fractional bits (18-bit words)
AF = 17           # a/b fractional bits (18-bit words)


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
    )
