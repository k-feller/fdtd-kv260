
import numpy as np

#Every index will be row major. Ca/Da for upper Ez/Hy values will be packed with the associated
#field pair, Ca/Da for left Hx value packed with each pair. 6 sets of remaining constants for
#the rest for each field type. Handle psi coefficients in separate function

def pack_fields(name, field, field_ca, field_cb, horizontal = False, include_coef = True):
    
    field_mask = (1 << 27) - 1
    const_mask = (1 << 18) - 1
    
    consts_list = []
    
    if horizontal:
        for y in range(4):
            for x in range(2):
                ca_l = field_ca[y::4, x*2::4].ravel() & const_mask
                f_l = field[y::4, x*2::4].ravel() & field_mask
                f_r = field[y::4, x*2+1::4].ravel() & field_mask
                
                with open (f"mem/{name}_field_{y*2+x}.mem", "w") as f:
                    for cl, fl, fr in zip(ca_l, f_l, f_r):
                        f.write(f"{cl:018b}_{fl:027b}_{fr:027b}\n")
                
                
                consts_list.append(field_ca[y::4, x*2+1::4].ravel() & const_mask)
                consts_list.append(field_cb[y::4, x*2::4].ravel() & const_mask)
                consts_list.append(field_cb[y::4, x*2+1::4].ravel() & const_mask)
        
        if(include_coef):
            for i in range(6):
                a, b, c, d = consts_list[i*4: (i+1)*4]
                
                with open (f"mem/{name}_coef_{i}.mem", "w") as f:
                    for g, h, j, k in zip(a, b, c, d):
                        f.write(f"{g:018b}_{h:018b}_{j:018b}_{k:018b}\n")
                    
    else:
        for y in range(2):
            for x in range(4):
                ca_up = field_ca[y*2::4, x::4].ravel() & const_mask
                f_up = field[y*2::4, x::4].ravel() & field_mask
                f_down = field[y*2+1::4, x::4].ravel() & field_mask
                
                with open (f"mem/{name}_field_{y*4+x}.mem", "w") as f:
                    for ca, fup, fdown in zip(ca_up, f_up, f_down):
                        f.write(f"{ca:018b}_{fup:027b}_{fdown:027b}\n")
                
                
                consts_list.append(field_ca[y*2+1::4, x::4].ravel() & const_mask)
                consts_list.append(field_cb[y*2::4, x::4].ravel() & const_mask)
                consts_list.append(field_cb[y*2+1::4, x::4].ravel() & const_mask)
        
        if(include_coef):
            for i in range(6):
                a, b, c, d = consts_list[i*4: (i+1)*4]
                
                with open (f"mem/{name}_coef_{i}.mem", "w") as f:
                    for g, h, j, k in zip(a, b, c, d):
                        f.write(f"{g:018b}_{h:018b}_{j:018b}_{k:018b}\n")
                    
                    
#just put all the pml constants in one array, 0-31 ez_x, 32-63 ez_y, 64-95 hx, 96-127 hy
def pack_pml_consts(ez_x_a, ez_x_b, ez_y_a, ez_y_b, hx_a, hx_b, hy_a, hy_b):
    
    mask = (1 << 18) - 1
    
    table = [(ez_x_a, ez_x_b, 'c'), (ez_y_a, ez_y_b, 'r'), (hx_a, hx_b, 'r'), (hy_a, hy_b, 'c')]
    
    indices = cells = list(range(0, 16)) + list(range(240, 256))
    
    with open("mem/psi_coef.mem", "w") as f:
        for a_arr, b_arr, orient in table:
            for r in (range(0, 16), range(240, 256)):
                for i in r:
                    if(orient == 'c'):
                        a = a_arr[i, 0] & mask
                        b = b_arr[i, 0] & mask
                    else:
                        a = a_arr[0, i] & mask
                        b = b_arr[0, i] & mask
                    
                    f.write(f"{a:018b}_{b:018b}\n")