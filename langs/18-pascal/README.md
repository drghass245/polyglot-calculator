# Delphi / Object Pascal

Compiled with Free Pascal in `objfpc` mode. The release has a ready `calc`.

To build it, use `sudo apt install fp-compiler` or
https://www.freepascal.org/download.html, create a `build` folder, then:

    fpc -O2 -v0 -FEbuild -ocalc calc.pas                  # Linux
    fpc -Px86_64 -O2 -v0 -FEbuild -ocalc.exe calc.pas     # Windows

The program lands in `build`; move it up one level.
