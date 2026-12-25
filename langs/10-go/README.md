# Go

Button interface. The parser and the drawing code are in `calc.go`; `term_unix.go` and
`term_windows.go` switch the terminal to raw mode with system calls.

The release has a compiled `calc`. With Go from https://go.dev/dl (or `sudo apt install
golang-go`): `go build -o calc .`
