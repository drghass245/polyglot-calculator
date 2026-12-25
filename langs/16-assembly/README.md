# Assembly (x86-64, NASM)

No C library: the program talks to the Linux kernel directly, or to kernel32 when assembled with
`-DWINDOWS`. The parser is recursive descent on SSE2 doubles, `^` and `%` go through the x87 FPU,
and the number formatting is written out by hand.

The release has a built `calc`. To build it yourself, with NASM from https://www.nasm.us:

    nasm -f elf64 -o calc.o calc.asm && ld -o calc calc.o

On Windows gcc from MinGW-w64 (https://www.msys2.org) does the linking:

    nasm -f win64 -DWINDOWS -o calc.obj calc.asm
    gcc -nostdlib -o calc.exe calc.obj -lkernel32 -Wl,-e,start -Wl,--subsystem,console
