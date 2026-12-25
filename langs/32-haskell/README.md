# Haskell

The release has a compiled `calc`. With GHC from https://www.haskell.org/ghcup (or `sudo apt
install ghc`): `ghc -O -o calc calc.hs`

Remainders and output digits are computed with `Rational`, so no precision is lost there.
