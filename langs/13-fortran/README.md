# Fortran

The release has a compiled `calc`. To build it yourself:

    gfortran -O2 -o calc calc.f90              # Linux
    gfortran -O2 -static -o calc.exe calc.f90  # Windows, MinGW-w64 from https://www.msys2.org
