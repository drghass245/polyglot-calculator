# Swift

The release has a compiled `calc`; on Windows keep the DLLs next to it.

To build it, install Swift from https://swift.org/install:

    swiftc -O -static-stdlib -o calc calc.swift   # Linux
    swiftc -O -o calc.exe calc.swift              # Windows
