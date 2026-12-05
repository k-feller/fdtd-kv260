"""
Run the FDTD accelerator from PYNQ using the .mem files math_test.py already writes.

Typical use in a Jupyter notebook on the board (all files in the same folder):

    from pynq import Overlay
    ol = Overlay("design_1_wrapper.bit")      # design_1_wrapper.hwh next to it
    import fdtd_board as fb
    board = fb.FdtdBoard(ol.fdtd_ctrl_0)

    board.load_all()                          # 12 URAMs, ~200k words
    board.run(15)                             # same step count as math_test.py
    board.compare_all()                       # vs the *_done.mem files

Each .mem line is one 72-bit word as a binary string, and the line number is the
URAM address (same C-order flatten math_test.py uses).
"""
import time

# Register byte offsets (slv_reg index * 4)
DATA_LO, DATA_HI, CTRL = 0x00, 0x04, 0x08
RD_ADDR = 0x10
RD_LO, RD_HI, RD_TOP = 0x14, 0x18, 0x1C
STATUS = 0x20

N_WORDS = 2 ** 14   # 128 x 128 words per URAM

# (file, write-select).  Selects 0-5 are the field URAMs, 6-11 the constants.
INIT_FILES = [
    ("ez_left_init.mem", 0), ("ez_right_init.mem", 1),
    ("hy_left_init.mem", 2), ("hy_right_init.mem", 3),
    ("hx_top_init.mem", 4), ("hx_bot_init.mem", 5),
    ("ez_c_left.mem", 6), ("ez_c_right.mem", 7),
    ("hy_c_left.mem", 8), ("hy_c_right.mem", 9),
    ("hx_c_top.mem", 10), ("hx_c_bot.mem", 11),
]
# Reference results.  Only the field URAMs (0-5) can be read back.
DONE_FILES = [
    ("ez_left_done.mem", 0), ("ez_right_done.mem", 1),
    ("hy_left_done.mem", 2), ("hy_right_done.mem", 3),
    ("hx_top_done.mem", 4), ("hx_bot_done.mem", 5),
]


def load_mem(path):
    """Read a .mem file of 72-bit binary strings into a list of Python ints."""
    with open(path) as f:
        return [int(line, 2) for line in f if line.strip()]


def s27(v):
    """27-bit two's complement -> signed int."""
    v &= (1 << 27) - 1
    return v - (1 << 27) if v >> 26 else v


class FdtdBoard:
    def __init__(self, ip):
        self.ip = ip

    # ---- low level -------------------------------------------------------
    def status(self):
        s = self.ip.read(STATUS)
        return {"busy": s & 1, "done": (s >> 1) & 1}

    def _write_word(self, sel, addr, data):
        ip = self.ip
        ip.write(DATA_LO, data & 0xFFFFFFFF)
        ip.write(DATA_HI, (data >> 32) & 0xFFFFFFFF)
        ip.write(CTRL, (0b01 << 30) | (sel << 22) | (addr << 8) | (data >> 64))

    def _read_word(self, sel, addr):
        ip = self.ip
        ip.write(RD_ADDR, (sel << 14) | addr)
        return (((ip.read(RD_TOP) & 0xFF) << 64)
                | (ip.read(RD_HI) << 32) | ip.read(RD_LO))

    def write_uram(self, sel, addr, data):
        assert 0 <= sel <= 11 and 0 <= addr < N_WORDS and 0 <= data < 2 ** 72
        assert not self.status()["busy"], "can't write while running"
        self._write_word(sel, addr, data)

    def read_uram(self, sel, addr):
        assert 0 <= sel <= 5 and 0 <= addr < N_WORDS
        assert not self.status()["busy"], "can't read while running"
        return self._read_word(sel, addr)

    def run(self, steps, timeout=30.0):
        assert 1 <= steps < 2 ** 20
        assert not self.status()["busy"], "already running"
        self.ip.write(CTRL, (0b10 << 30) | steps)
        t0 = time.time()
        while not self.status()["done"]:
            if time.time() - t0 > timeout:
                raise TimeoutError("done never went high")
        return time.time() - t0

    # ---- bulk ------------------------------------------------------------
    def load_uram(self, sel, words):
        assert len(words) == N_WORDS, f"expected {N_WORDS} words, got {len(words)}"
        assert not self.status()["busy"], "can't write while running"
        for addr, w in enumerate(words):
            self._write_word(sel, addr, w)

    def read_all(self, sel):
        assert not self.status()["busy"], "can't read while running"
        return [self._read_word(sel, a) for a in range(N_WORDS)]

    def load_all(self, folder=".", files=INIT_FILES):
        for name, sel in files:
            t0 = time.time()
            self.load_uram(sel, load_mem(f"{folder}/{name}"))
            print(f"loaded {name:22s} -> URAM {sel:2d}  ({time.time() - t0:.1f}s)")

    # ---- checking --------------------------------------------------------
    def compare(self, sel, ref_words, name=""):
        """Compare one field URAM to reference words.  Prints and returns a summary."""
        got = self.read_all(sel)
        bad = [a for a in range(N_WORDS) if got[a] != ref_words[a]]
        max_lsb = 0
        for a in bad:
            for shift in (27, 0):   # the two 27-bit values in each word
                d = abs(s27(got[a] >> shift) - s27(ref_words[a] >> shift))
                max_lsb = max(max_lsb, d)
            if (got[a] ^ ref_words[a]) >> 54:   # unexpected nonzero upper bits
                max_lsb = max(max_lsb, 1 << 27)
        print(f"URAM {sel:2d} {name:24s}: {len(bad):6d} / {N_WORDS} words differ, "
              f"max diff {max_lsb} LSB")
        return {"sel": sel, "n_bad": len(bad), "max_lsb": max_lsb,
                "bad_addrs": bad[:20], "data": got}

    def compare_all(self, folder=".", files=DONE_FILES):
        return [self.compare(sel, load_mem(f"{folder}/{name}"), name)
                for name, sel in files]
