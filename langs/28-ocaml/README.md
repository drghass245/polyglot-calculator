# OCaml

The release has a compiled `calc`. With OCaml from https://ocaml.org/install (or `sudo apt install
ocaml`):

    ocamlopt -I +unix unix.cmxa calc.ml -o calc
