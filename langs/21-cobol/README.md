# COBOL (GnuCOBOL)

Recursion doesn't come naturally to COBOL, so the parser is a loop with two stacks kept in
`OCCURS` tables, one for values and one for operators.

GnuCOBOL does floating-point arithmetic through its own decimal numbers. Everyday expressions come
out the same as in the other versions, but long chains of `*` and `%` on large numbers may differ
in the last digits.

The Linux release has a compiled `calc` that needs the GnuCOBOL runtime: `sudo apt install
libcob4t64` (`libcob4` on older systems). There is no ready program for Windows.

To build it, use `sudo apt install gnucobol3` or https://gnucobol.sourceforge.io:

    cobc -x -free -O -o calc calc.cob
