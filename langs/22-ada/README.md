# Ada

The release has a compiled `calc`. To build it, install GNAT (`sudo apt install gnat`, or Alire
from https://alire.ada.dev on Windows), create a `build` folder and run

    gnatmake -q -O2 -D build calc.adb -o calc
