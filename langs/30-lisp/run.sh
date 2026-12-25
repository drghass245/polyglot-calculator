#!/bin/sh
exec sbcl --script "$(dirname "$0")/calc.lisp" "$@"
