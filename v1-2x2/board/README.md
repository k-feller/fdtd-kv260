## Instructions for using these files on the KV260

1. Flash Ubuntu Desktop 22.04 from the following link
https://ubuntu.com/download/amd#kria-k26 (as of Dec 2026
24.04 is not supported by PYNQ)

2. Run the following commands from any directory:

    git clone https://github.com/Xilinx/Kria-PYNQ.git

    cd Kria-PYNQ/

    sudo bash install.sh -b KV260
    
3. Open JupyterLab at kria:9090/lab. If that doesn't load, run hostname 
-I on the board and use \<that-ip\>:9090/lab instead (password: xilinx).

4. In the browser UI upload this entire directory, then just run
run_current_setups.py


Note: I am focused on v2 currently, when it is complete I will add files for
it to generate different structures, these files are just meant to be
a quick example.

The python scripts in this directory are AI generated (Claude). I gave it my previous python script that generates the .mem files for the testbench and the register map/instructions for the AXI Lite interface
