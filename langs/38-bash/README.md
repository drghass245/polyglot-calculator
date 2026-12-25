# Bash

Bash only has integers, so the script brings its own numbers: a string of digits plus a decimal
exponent. Results are computed exactly and then rounded to the nearest double, which keeps them in
line with the other versions. `^` with a fractional exponent uses series for `exp` and `ln`.

It takes about 0.1 s per expression.

Nothing to install on Linux. On Windows use Git Bash from https://git-scm.com/download/win.
