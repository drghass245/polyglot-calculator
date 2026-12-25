# Polyglot Calculator

The same small calculator in 50 programming languages. It started with the usual ones like Python
and C and went as far as COBOL, x86-64 assembly, SQL, VHDL and WebAssembly.

Each version uses only what comes with its language, and they all run on Linux and Windows.

| | | | | |
|---|---|---|---|---|
| [Python](langs/01-python) * | [Rust](langs/11-rust) * | [COBOL](langs/21-cobol) | [Scala](langs/31-scala) | [Erlang](langs/41-erlang) |
| [C](langs/02-c) * | [PHP](langs/12-php) | [Ada](langs/22-ada) | [Haskell](langs/32-haskell) | [F#](langs/42-fsharp) |
| [Java](langs/03-java) * | [Fortran](langs/13-fortran) | [Objective-C](langs/23-objective-c) | [TypeScript](langs/33-typescript) | [FreeBASIC](langs/43-freebasic) |
| [C++](langs/04-cpp) * | [Perl](langs/14-perl) | [Ruby](langs/24-ruby) | [Standard ML](langs/34-sml) | [Groovy](langs/44-groovy) |
| [C#](langs/05-csharp) * | [MATLAB](langs/15-matlab) | [Prolog](langs/25-prolog) | [XSLT](langs/35-xslt) | [PowerShell](langs/45-powershell) |
| [JavaScript](langs/06-javascript) * | [Assembly](langs/16-assembly) | [Lua](langs/26-lua) | [Clojure](langs/36-clojure) | [SystemVerilog](langs/46-systemverilog) |
| [R](langs/07-r) | [Swift](langs/17-swift) | [Kotlin](langs/27-kotlin) | [Awk](langs/37-awk) | [Tcl](langs/47-tcl) |
| [SQL](langs/08-sql) | [Delphi / Object Pascal](langs/18-pascal) | [OCaml](langs/28-ocaml) | [Bash](langs/38-bash) | [VHDL](langs/48-vhdl) |
| [Visual Basic](langs/09-visualbasic) | [Dart](langs/19-dart) | [D](langs/29-d) | [Crystal](langs/39-crystal) | [WebAssembly](langs/49-webassembly) |
| [Go](langs/10-go) * | [Julia](langs/20-julia) | [Common Lisp](langs/30-lisp) | [Elixir](langs/40-elixir) | [Zig](langs/50-zig) |

\* has buttons in the terminal, the rest are a plain `> ` prompt.

## Running it

Download the Linux or Windows zip from [Releases](../../releases), open a language folder and start
`run.sh` or `run.bat`:

```sh
./langs/01-python/run.sh
```

Compiled languages are already built in the zip (except COBOL on Windows). For the others you need
the interpreter or a runtime such as Java; the README in each folder says where to get it.

If you cloned the repository instead, the script compiles the program on the first run, so you need
the compiler.

To calculate many lines at once, pass them on standard input:

```sh
echo "2+2*2" | ./langs/16-assembly/run.sh --batch
```

At the prompt, `q` quits. In the button versions you type on the keyboard: Enter or `=` calculates,
Backspace deletes, `c` clears, Esc quits.

## What it can do

`+ - * / % ^`, parentheses, unary minus and decimals.

```
2^3^2     512
-2^2      -4
-7 % 3    -1
0.1+0.2   0.3
10^20     1e+20
1/0       Error: division by zero
```

Numbers are doubles printed with 12 significant digits, like `printf("%.12g")` in C. Lines longer
than 1000 characters, nesting deeper than 100 and unknown characters give `Error: syntax`.

All versions pass the same set of test expressions. The one to watch is COBOL, which has its own
decimal arithmetic and can differ in the last digits on long calculations.

## License

[MIT](LICENSE). The zips also contain libraries from other projects, listed in `THIRD-PARTY.md`
inside each zip.
