# WebAssembly

Written directly in the text format (`calc.wat`) against the WASI interface, not compiled from
another language.

WebAssembly has no `pow`, `ln`, `exp` or `fmod`, so they are in the source: `ln` as an atanh series
after splitting off the exponent, `exp` as a Taylor series, `fmod` by subtracting powers of two.
Output digits come from a small big-number routine that works in linear memory.

Runs on wasmtime (https://wasmtime.dev), which takes the `.wat` file as it is.
