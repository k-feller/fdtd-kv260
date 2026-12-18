"""PYNQ driver for the FDTD design on the KV260.

All field and coefficient arrays are 256x256 *integer* arrays, already in fixed
point (the same thing you hand to mem_layout.py): fields 27 bit, coefficients 18 bit.
"""
import time

import numpy as np

# Names in your block design. Check with: print(Overlay("x.bit").ip_dict.keys())
CORE_NAME = "fdtd_top_0"
DMA_NAME = "axi_dma_0"

CTRL, NUM_STEPS, SIM_FLAGS, STATUS = 0x00, 0x04, 0x08, 0x0C
PSI_A, PSI_B, PSI_CMD, ID = 0x10, 0x14, 0x18, 0x1C
START_SIM, START_READ, RST_WRITES, RST_READS = 1, 2, 4, 8
BUSY, WRITE_DONE, READ_IDLE = 1, 2, 4

N = 256
DEPTH = 4096                        # words per RAM
WRITE_BYTES = 44 * DEPTH * 9        # 44 RAMs of 72-bit words
READ_BYTES = 24 * DEPTH * 54 // 8   # 24 RAMs of 54-bit field pairs

# (row, col) of the two cells in each field RAM, in RAM order
HX_CELLS = [((y, 2 * x), (y, 2 * x + 1)) for y in range(4) for x in range(2)]       # side by side
EY_CELLS = [((2 * y, x), (2 * y + 1, x)) for y in range(2) for x in range(4)]       # Ez, Hy: stacked


# ---------------------------------------------------------------- packing

def _bits(arr, width, name):
    """Range check a signed integer array, return its two's complement bits as uint64."""
    arr = np.asarray(arr)
    if not np.issubdtype(arr.dtype, np.integer):
        raise TypeError(f"{name}: expected fixed-point integers, got {arr.dtype}")
    lo, hi = -(1 << (width - 1)), (1 << (width - 1)) - 1
    if arr.min() < lo or arr.max() > hi:
        raise ValueError(f"{name}: values outside signed {width}-bit range")
    return arr.astype(np.int64).view(np.uint64) & np.uint64((1 << width) - 1)


def _grid(arr, width, name):
    arr = np.asarray(arr)
    if arr.shape != (N, N):
        raise ValueError(f"{name}: expected shape (256, 256), got {arr.shape}")
    return _bits(arr, width, name)


def _cell(arr, rc):
    """One cell position of every 4x4 block, in RAM address order."""
    return arr[rc[0]::4, rc[1]::4].ravel()


def _put(out, sel, top18, low54):
    """Store {top18, low54} as 4096 little-endian 9-byte words into RAM number sel."""
    lo = low54 | (top18 << np.uint64(54))          # upper bits fall off here...
    out[sel, :, :8] = lo.astype("<u8").view(np.uint8).reshape(DEPTH, 8)
    out[sel, :, 8] = top18 >> np.uint64(10)        # ...and go in the 9th byte


def _cat(values, width):
    """Concatenate uint64 arrays, first one in the MSBs."""
    word = values[0]
    for v in values[1:]:
        word = (word << np.uint64(width)) | v
    return word


def pack(*, ez, hx, hy, ca_ez, cb_ez, da_hx, db_hx, da_hy, db_hy,
         sources, masks, out=None):
    """Build the full DMA write image (1,622,016 bytes).

    sources: 4 sequences (a, b, c, d) of up to 4096 samples, zero padded.
    masks:   4 arrays (a, b, c, d) of shape (256, 256), 0/1 or bool.
    """
    if out is None:
        out = np.empty(WRITE_BYTES, np.uint8)
    out = out.reshape(44, DEPTH, 9)

    # RAM order: 0-7 Hx, 8-15 Hy, 16-23 Ez, then constants 24-29 Hx, 30-35 Hy, 36-41 Ez
    for f, (name, field, ca, cb, cells) in enumerate((
            ("hx", hx, da_hx, db_hx, HX_CELLS),
            ("hy", hy, da_hy, db_hy, EY_CELLS),
            ("ez", ez, ca_ez, cb_ez, EY_CELLS))):
        field = _grid(field, 27, name)
        ca = _grid(ca, 18, f"{name} ca")
        cb = _grid(cb, 18, f"{name} cb")

        consts = []
        for i, (p, q) in enumerate(cells):
            pair = _cat([_cell(field, p), _cell(field, q)], 27)
            _put(out, f * 8 + i, _cell(ca, p), pair)
            consts += [_cell(cb, p), _cell(ca, q), _cell(cb, q)]

        for i in range(6):
            a, b, c, d = consts[4 * i:4 * i + 4]
            _put(out, 24 + f * 6 + i, a, _cat([b, c, d], 18))

    # RAM 42: source values, one word per time step
    if len(sources) != 4 or len(masks) != 4:
        raise ValueError("need exactly 4 sources and 4 masks (use zeros for unused ones)")
    padded = []
    for s in sources:
        s = np.asarray(s)
        if s.ndim != 1 or not 1 <= len(s) <= DEPTH:
            raise ValueError("each source must be 1-D with 1 to 4096 samples")
        full = np.zeros(DEPTH, np.uint64)
        full[:len(s)] = _bits(s, 18, "source")
        padded.append(full)
    a, b, c, d = padded
    _put(out, 42, a, _cat([b, c, d], 18))

    # RAM 43: source masks, one word per 4x4 block, 4 bits per cell {a, b, c, d}
    sel = np.zeros((N, N), np.uint64)
    for m in masks:
        m = np.asarray(m)
        if m.shape != (N, N) or not np.isin(m, (0, 1)).all():
            raise ValueError("each mask must be 256x256 containing only 0/1")
        sel = (sel << np.uint64(1)) | m.astype(np.uint64)
    word = _cat([_cell(sel, (y, x)) for y in range(4) for x in range(4)], 4)
    out[43, :, :8] = word.astype("<u8").view(np.uint8).reshape(DEPTH, 8)
    out[43, :, 8] = 0

    return out.reshape(-1)


def unpack(raw):
    """Turn the 663,552 byte readback into (ez, hx, hy) int32 arrays."""
    data = np.zeros(READ_BYTES + 1, np.uint8)    # +1 so the last 8-byte view fits
    data[:READ_BYTES] = raw
    groups = READ_BYTES // 27                    # 27 bytes = four 54-bit words

    words = np.empty((groups, 4), np.uint64)
    for k in range(4):
        offset, shift = divmod(54 * k, 8)
        view = np.ndarray((groups,), "<u8", buffer=data, offset=offset, strides=(27,))
        words[:, k] = (view >> np.uint64(shift)) & np.uint64((1 << 54) - 1)
    words = words.reshape(24, DEPTH).view(np.int64)

    first = (words >> 27).astype(np.int32)
    second = (words & ((1 << 27) - 1)).astype(np.int32)
    sign = np.int32(1 << 26)
    first, second = (first ^ sign) - sign, (second ^ sign) - sign

    fields = []
    for f, cells in enumerate((HX_CELLS, EY_CELLS, EY_CELLS)):
        grid = np.empty((N, N), np.int32)
        for i, (p, q) in enumerate(cells):
            for (row, col), vals in ((p, first), (q, second)):
                grid[row::4, col::4] = vals[f * 8 + i].reshape(64, 64)
        fields.append(grid)
    hx, hy, ez = fields
    return ez, hx, hy


# ---------------------------------------------------------------- hardware

class FDTD:
    def __init__(self, bitfile, core=CORE_NAME, dma=DMA_NAME):
        from pynq import Overlay, allocate       # here so pack/unpack work off-board

        self.ol = Overlay(bitfile)               # needs the matching .hwh beside the .bit
        self.core = getattr(self.ol, core)
        self.dma = getattr(self.ol, dma)
        if self.core.read(ID) != 0xFD7D0001:
            raise RuntimeError("ID register mismatch, check the core name / address map")

        # DMA buffers live in contiguous DDR; allocate once and reuse
        self.tx = allocate(WRITE_BYTES, dtype=np.uint8)
        self.rx = allocate(READ_BYTES, dtype=np.uint8)
        self._staging = np.empty(WRITE_BYTES, np.uint8)   # ordinary cached RAM
        self.times = {}                          # seconds, filled in by write / run / read
        self.steps = 0

    def _wait(self, done, what, timeout):
        end = time.monotonic() + timeout
        while not done():
            if time.monotonic() > end:
                raise TimeoutError(f"{what} timed out, STATUS=0x{self.core.read(STATUS):x}")

    def _check_idle(self):
        if self.core.read(STATUS) & BUSY:
            raise RuntimeError("simulation still running")

    def load_pml(self, ez_x_a, ez_x_b, ez_y_a, ez_y_b, hx_a, hx_b, hy_a, hy_b):
        """Same arguments as pack_pml_consts in mem_layout.py (1-D length 256 also works)."""
        self._check_idle()                       # hardware ignores these while busy
        table = ((ez_x_a, ez_x_b, "col"), (ez_y_a, ez_y_b, "row"),
                 (hx_a, hx_b, "row"), (hy_a, hy_b, "col"))
        cells = list(range(16)) + list(range(240, 256))
        for array, (a, b, orient) in enumerate(table):
            vec = []
            for arr in (a, b):
                arr = np.asarray(arr)
                if arr.ndim == 2:
                    arr = arr[0, :] if orient == "col" else arr[:, 0]
                vec.append(_bits(arr[cells], 18, "pml coefficient"))
            for n in range(32):
                idx, lane = divmod(n, 4)
                self.core.write(PSI_A, int(vec[0][n]))
                self.core.write(PSI_B, int(vec[1][n]))
                self.core.write(PSI_CMD, idx | (array << 3) | (lane << 5))

    def write(self, **arrays):
        """Load every field, coefficient, source and mask. Arguments as for pack()."""
        self._check_idle()
        t0 = time.perf_counter()
        pack(**arrays, out=self._staging)
        np.copyto(self.tx, self._staging)        # one bulk copy into the DMA buffer
        t1 = time.perf_counter()

        self.core.write(CTRL, RST_WRITES)        # required before every write
        ch = self.dma.sendchannel
        ch.transfer(self.tx)
        self._wait(lambda: ch.idle, "DMA send", 2)
        ch.wait()
        self._wait(lambda: self.core.read(STATUS) & WRITE_DONE, "write_done", 1)
        t2 = time.perf_counter()
        self.times["write"] = t2 - t0
        self.times["write_pack"] = t1 - t0       # the part of write spent packing/copying

    def run(self, steps, new_calc=True, recur=(False, False, False, False), timeout=120):
        """Run `steps` time steps. new_calc=False keeps the PML psi state (resume)."""
        if not 1 <= steps < (1 << 20):
            raise ValueError("steps must be 1 .. 2^20-1")
        self._check_idle()
        self.steps = steps
        flags = int(bool(new_calc)) | sum(int(bool(r)) << (i + 1) for i, r in enumerate(recur))
        self.core.write(NUM_STEPS, steps)
        self.core.write(SIM_FLAGS, flags)
        t0 = time.perf_counter()
        self.core.write(CTRL, START_SIM)
        self._wait(lambda: not self.core.read(STATUS) & BUSY, "simulation", timeout)
        self.times["sim"] = time.perf_counter() - t0

    def read(self):
        """Return (ez, hx, hy) as 256x256 int32 arrays."""
        self._check_idle()
        self._wait(lambda: self.core.read(STATUS) & READ_IDLE, "read_idle", 1)
        t0 = time.perf_counter()
        ch = self.dma.recvchannel
        ch.transfer(self.rx)                     # arm the DMA before starting the stream
        self.core.write(CTRL, START_READ)
        self._wait(lambda: ch.idle, "DMA receive", 2)
        ch.wait()                                # also handles cache invalidation
        t1 = time.perf_counter()
        fields = unpack(np.array(self.rx))       # copy out of the DMA buffer first
        t2 = time.perf_counter()
        self.times["read"] = t2 - t0
        self.times["read_unpack"] = t2 - t1      # the part of read spent copying/unpacking
        return fields

    def print_times(self):
        t = self.times
        print(f"write: {1e3 * t['write']:8.1f} ms  (packing {1e3 * t['write_pack']:.1f} ms)")
        if "sim" in t:
            print(f"sim:   {1e3 * t['sim']:8.1f} ms  ({self.steps} steps, "
                  f"{self.steps / t['sim']:.0f} steps/s)")
        print(f"read:  {1e3 * t['read']:8.1f} ms  (unpacking {1e3 * t['read_unpack']:.1f} ms)")


# ---------------------------------------------------------------- example

if __name__ == "__main__":
    zero = np.zeros((N, N), np.int32)
    rng = np.random.default_rng(0)

    def noise():
        return rng.integers(-(1 << 26), 1 << 26, (N, N))

    # Loopback test: write random fields, read them back without running.
    ez, hx, hy = noise(), noise(), noise()
    sim = FDTD("fdtd.bit")
    sim.write(ez=ez, hx=hx, hy=hy,
              ca_ez=zero, cb_ez=zero, da_hx=zero, db_hx=zero, da_hy=zero, db_hy=zero,
              sources=[np.zeros(1, np.int32)] * 4, masks=[zero] * 4)
    got = sim.read()

    for name, want, have in zip(("ez", "hx", "hy"), (ez, hx, hy), got):
        print(name, "OK" if np.array_equal(want, have) else
              f"{np.count_nonzero(want != have)} mismatches")
    sim.print_times()
