
import numpy as np

#rtl doesn't overflow, not going to match it since it'ss a failure if it does
#regardless of how it behaves
def quantize(data, shift):
    half_lsb = 1 << (shift-1)
    x = data + half_lsb
    tie = (x & ((1 << shift) - 1)) == 0
    out = x >> shift
    return out - (tie & (out & 1))
    
#for the sources
def wave_value(source, recur, step):
    if recur:
        return source[step % len(source)]
    return source[step] if step < len(source) else 0
    
#INPUTS NEED TO BE INT64 EXCEPT RECUR IS BOOLEAN
#expecting the constants to include the bounds, will trim them in here, but since those
#need to be included for the actual data loaded for rtl sim, I figure its better to just avoid
#confusion by having the whole array from wherever it is defined passed in here.
def simulate(ez, hx, hy, ez_ca, ez_cb, hx_da, hx_db, hy_da, hy_db, ez_x_a, ez_x_b, ez_y_a, ez_y_b,
        hx_a, hx_b, hy_a, hy_b, num_steps, mask_a, mask_b, mask_c, mask_d, source_a, source_b, source_c,
        source_d, source_a_recur, source_b_recur, source_c_recur, source_d_recur):
        
    ez, hx, hy = ez.copy(), hx.copy(), hy.copy()
    
    #only update interior of H, excluding the longer dimension since no E on either side
    row_slice = (slice(1, 256), slice(None))
    col_slice = (slice(None), slice(1, 256)) 
    
    psi_ez_x = np.zeros((256, 256), dtype=np.int64)
    psi_ez_y = np.zeros((256, 256), dtype=np.int64)
    psi_hy = np.zeros((256, 255), dtype=np.int64)
    psi_hx = np.zeros((255, 256), dtype=np.int64)
    
    for i in range(num_steps):
        #H update
        #take differences
        e_dx = ez[:, :-1] - ez[:, 1:]
        e_dy = ez[1:, :] - ez[:-1, :]
        
        #in rtl psi is kept at zero at bounds through a,b = 0/wrapping for other end, so that
        #it can get fed in without special logic while keeping the H bounds 0, the behavior
        #should match doing it "properly" here
        psi_hy = quantize(hy_b[col_slice] * psi_hy + hy_a[col_slice] * e_dx, 17)
        psi_hx = quantize(hx_b[row_slice] * psi_hx + hx_a[row_slice] * e_dy, 17)
        hy[col_slice] = quantize(hy_da[col_slice] * hy[col_slice] + hy_db[col_slice] * (e_dx + psi_hy), 16)
        hx[row_slice] = quantize(hx_da[row_slice] * hx[row_slice] + hx_db[row_slice] * (e_dy + psi_hx), 16)
        
        
        #E update
        hx_dy = hx[1:, :] - hx[:-1, :]
        hy_dx = hy[:, 1:] - hy[:, :-1]
        
        psi_ez_x = quantize(ez_x_b * psi_ez_x + ez_x_a * hy_dx, 17)
        psi_ez_y = quantize(ez_y_b * psi_ez_y + ez_y_a * hx_dy, 17)
        source_add = (mask_a * wave_value(source_a, source_a_recur, i)
                    + mask_b * wave_value(source_b, source_b_recur, i)
                    + mask_c * wave_value(source_c, source_c_recur, i)
                    + mask_d * wave_value(source_d, source_d_recur, i)) << 4
        ez = quantize(ez * ez_ca + ez_cb * ((hx_dy + psi_ez_y) - (hy_dx + psi_ez_x)), 16) + source_add
        
        
    return ez, hx, hy