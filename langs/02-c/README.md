# C

Button interface. Raw keyboard input comes from `termios` on Linux and `conio.h` on Windows.

The release has a compiled `calc`. To build it yourself:

    gcc -O2 -o calc calc.c -lm                 # Linux
    gcc -O2 -static -o calc.exe calc.c         # Windows, MinGW-w64 from https://www.msys2.org
