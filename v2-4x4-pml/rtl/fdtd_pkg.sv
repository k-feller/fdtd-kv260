`timescale 1ns / 1ps


// This module was AI generated (Claude) based on the sheet I wrote at docs/signals_table.xlsx
// and the parameters from the written descriptions I gave the AI of my design.
// There have been some minor modifications by me, mainly deleting parameters I never referenced and
// changing a couple values as I adjusted my design a bit (as of 11/29 I only changed some values to
// make my PML boundary 16 cells instead of 12 to more fully utilize the BRAM primitives).
// Also added the two boundary signals, that was a design oversight noticed while writing the other modules,
// Excel sheet is updated correspondingly.

// Manually added some stuff for source injection as well.

//////////////////////////////////////////////////////////////////////////////////
// Package: fdtd_pkg
//
// Single source of truth for grid geometry, pipeline latencies, and the bundle
// types that cross module boundaries. Comments name the matching row of the
// signals table.
//
// DESIGN ASSUMPTIONS (deliberate constraints):
//  - ROW_BLOCKS is a power of two, so a block address is {row, col} and the
//    counter wraps to 0 at the end of the grid.
//  - The grid fills a URAM exactly (4096 words). The address-wrap trick relies on it.
//
// Timing convention (matches the table): a latency is the number of register
// stages on that path. "Timing = N" means the signal is valid during cycle N,
// with the base read address presented in cycle 0.
//////////////////////////////////////////////////////////////////////////////////

package fdtd_pkg;

    // ---------------- grid geometry (units are 4x4 blocks) ----------------
    localparam int BLOCK_DIM        = 4;
    localparam int CELLS_PER_BLOCK  = BLOCK_DIM * BLOCK_DIM;     // 16
    localparam int PAIRS_PER_BLOCK  = CELLS_PER_BLOCK / 2;       // 8
    localparam int ROW_BLOCKS       = 64;                        // blocks per row (= rows)
    localparam int COL_W            = $clog2(ROW_BLOCKS);        // 6
    localparam int ADDR_W           = 2 * COL_W;                 // 12
    localparam int N_BLOCKS         = ROW_BLOCKS * ROW_BLOCKS;   // 4096
    localparam int COL_LAST         = ROW_BLOCKS - 1;
    localparam int ADDR_LAST        = N_BLOCKS - 1;

    // E-pass read offsets (rely on the address wrapping at ADDR_W bits)
    localparam int HX_UP_E_OFFSET   = ROW_BLOCKS;                // +64
    localparam int HY_LEFT_E_OFFSET = 1;

    // ---------------- PML ----------------
    localparam int PML_BLOCKS_PER_SIDE = 4;                      // 16 cells
    localparam int PML_POSITIONS    = 2 * PML_BLOCKS_PER_SIDE;   // 8 (index 0..7)
    localparam int PML_IDX_W        = $clog2(PML_POSITIONS);     // 3
    localparam int PSI_DEPTH        = PML_POSITIONS * ROW_BLOCKS;// 512
    localparam int PSI_ADDR_W       = $clog2(PSI_DEPTH);         // 9

    // ---------------- widths ----------------
    localparam int FIELD_W     = 27;   // signed, 25 fractional bits
    localparam int COEF_W      = 18;   // signed
    localparam int URAM_W      = 72;
    localparam int NUM_STEPS_W = 20;
    localparam int WR_SEL_W    = 6;    // 48 URAM blocks
    localparam int RD_SEL_W    = 5;    // 24 field URAM blocks

    // ---------------- latencies (register stages) ----------------
    localparam int LAT_URAM    = 3;
    localparam int LAT_BRAM    = 2;
    localparam int LAT_STENCIL = 2;

    // Inside the PML-capable PE:
    //   stage 1: difference, then psi pair (mult, out), then sum, then field pair (mult, out)
    localparam int PSI_CALC    = 4;    // operands in -> psi_new out
    localparam int FIELD_CALC  = 7;    // psi_new out -> field out
    localparam int LAT_CALC    = PSI_CALC + FIELD_CALC;   // 7

    localparam int LAT_TOTAL   = LAT_URAM + LAT_STENCIL + LAT_CALC;   // field write timing
    localparam int LAT_PSI     = LAT_URAM + LAT_STENCIL + PSI_CALC;   // psi write timing
    localparam int PSI_RD_TIME = LAT_URAM + LAT_STENCIL - LAT_BRAM;   // psi read address timing
    //reset, index for a/b, arrive one cycle before PML data exits pml_store
    localparam int LAT_PML_IDX = LAT_URAM + LAT_STENCIL - 1;

    // ---------------- scalar types ----------------
    typedef logic signed [FIELD_W-1:0] field_t;
    typedef logic signed [COEF_W-1:0]  coef_t;
    typedef logic        [ADDR_W-1:0]  block_addr_t;

    // ---------------- calc_control -> field_store / pml_store / stencil ----------------
    typedef struct packed { block_addr_t base, hy0, hx0; }              rd_addr_field_t; // rd_addr_field (36b)
    typedef struct packed { block_addr_t wr_addr; logic e_en, h_en; }   field_write_t;   // field_write (14b)
    typedef struct packed { logic [PSI_ADDR_W-1:0] x, y; }              psi_addr_t;      // rd_addr_psi, wr_addr_psi (18b)
    typedef struct packed { logic x, y; }                               boundary_t;
    typedef struct packed { logic e_x, e_y, hx, hy; }                   psi_wr_en_t;     // wr_en_psi (4b)
    typedef struct packed { logic [PML_IDX_W-1:0] x, y; }               pml_index_t;     // pml_index (6b)
    typedef struct packed { logic first_row_ez, first_cell_ez; }        ez_edge_t;       // first_row_ez + first_cell_ez (2b)

    // ---------------- field_store -> stencil_window ----------------
    // A pair is two vertically (Ez, Hy) or horizontally (Hx) adjacent values.
    // "first" is the 27 MSBs: top for Ez/Hy, left for Hx.
    typedef struct packed { field_t first, second; }                    field_pair_t;    // 54b
    typedef field_pair_t [0:7] field_pair_bank_t;                                        // index 0 is row-major first
    typedef struct packed { field_pair_bank_t ez, hx, hy; }             field_data_t;    // field_data_out (1296b)

    // Constants for one pair: Ca/Cb (Da/Db for Hx, Hy) for first, then second.
    typedef struct packed { coef_t ca_first, cb_first, ca_second, cb_second; } const_word_t; // 72b
    typedef const_word_t [0:7] const_word_bank_t;
    typedef struct packed { const_word_bank_t ez, hx, hy; }             const_data_t;    // const_data_out (1728b)

    // ---------------- stencil_window -> compute_array ----------------
    typedef struct packed { field_t ez, hx_up, hx_bot, hy_left, hy_right; coef_t ca, cb; } e_cell_t;  // 171b
    typedef struct packed { field_t hx, ez_up, ez_bot;   coef_t da, db; }                  hx_cell_t; // 117b
    typedef struct packed { field_t hy, ez_left, ez_right; coef_t da, db; }                hy_cell_t; // 117b
    typedef e_cell_t  [0:15] ez_calc_in_t;                                                           // 2736b
    typedef hx_cell_t [0:15] hx_calc_in_t;                                                           // 1872b
    typedef hy_cell_t [0:15] hy_calc_in_t;                                                           // 1872b

    // ---------------- pml_store <-> compute_array ----------------
    typedef struct packed { field_t psi; coef_t a, b; }                 psi_cell_t;      // 63b
    typedef psi_cell_t [0:15] psi_in_t;                                                  // psi_e_x, psi_e_y, psi_hx, psi_hy (1008b)

    // 16 cell values of one block, row-major. Used for psi_*_new, ez_new, hx_new, hy_new (432b).
    typedef field_t [0:15] block_values_t;

    // ---------------- host (axi wrapper) interfaces ----------------
    typedef struct packed { logic [URAM_W-1:0] wr_data; block_addr_t wr_addr;
                            logic [WR_SEL_W-1:0] wr_sel; logic wr_en; } host_wr_t;       // write_package (91b)
    typedef struct packed { block_addr_t rd_addr; logic [RD_SEL_W-1:0] rd_sel; } host_rd_t; // read_ext (17b); rd_out is a field_pair_t
    typedef struct packed { logic init_calc; logic [NUM_STEPS_W-1:0] num_steps;
                                logic new_calc; logic [3:0] source_recur; } start_t; // start_package (22b)

    // psi a/b coefficient tables: 4 arrays x 4 lanes (position within a block) x 6 entries.
    // COEF_HX holds the coefficients for Hx's psi (y-type); COEF_HY for Hy's psi (x-type).
    typedef enum logic [1:0] { COEF_EZ_X = 2'b00, COEF_EZ_Y, COEF_HX, COEF_HY } coef_array_t;
    typedef struct packed { coef_t a, b; }                              coef_pair_t;     // 36b
    typedef struct packed { coef_pair_t data; logic [PML_IDX_W-1:0] idx;
                            coef_array_t array_sel; logic [1:0] lane_sel;
                            logic wr_en; } psi_coef_wr_t;                                // psi_const_write (44b)
                            
                            
    
    // E source injection structs:
    typedef logic signed [17:0] source_t;
    typedef struct packed { source_t a, b, c, d; } e_sources_t;
    typedef struct packed { logic a, b, c, d; } e_source_en_t;
    typedef e_source_en_t [0:15] source_selects_t;
    

endpackage
