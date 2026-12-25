# SystemVerilog

A hardware description language, so the calculator runs inside a simulator: the `initial` block of
a module reads standard input and evaluates each line with `real` numbers. `run.sh --batch` turns
into the simulator option `+batch`.

Needs Icarus Verilog 12: `sudo apt install iverilog`, or https://bleyer.org/icarus on Windows.
