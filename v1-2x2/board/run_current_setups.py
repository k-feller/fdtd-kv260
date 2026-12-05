from pynq import Overlay
import fdtd_board as fb, fdtd_plot as fp, fdtd_showcase as fs

STEPS = 10000

ol = Overlay("design_1.bit")
board = fb.FdtdBoard(ol.fdtd_ctrl_0)

# run_and_plot still shows the 3-field before/after plots for debugging
before, after = fp.run_and_plot(board, steps=STEPS)

# keep the data (so the figure can be remade off-board) + the two-panel showcase
fs.save_results(before, after, STEPS)
fs.showcase(before, after, STEPS)
