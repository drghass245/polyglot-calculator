# Objective-C

No Foundation, so it isn't tied to macOS. The parser is a class derived from `Object`, the root
class of the GNU runtime.

The release has a compiled `calc`. On Windows keep `libobjc-4.dll`, `libgcc_s_seh-1.dll` and
`libwinpthread-1.dll` next to it.

To build it, use `sudo apt install gobjc` or MinGW-w64 gcc with Objective-C from
https://www.msys2.org:

    gcc -std=gnu11 -O2 -o calc calc.m -lobjc -lm
