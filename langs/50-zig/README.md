# Zig

The release has a compiled `calc`. With Zig 0.15 from https://ziglang.org/download:

    zig build-exe -O ReleaseSafe -femit-bin=calc calc.zig

Zig's formatter stops at 17 exact digits, so the output is rounded from a big integer.
