// Basic calculator: REPL, or batch mode with --batch / piped stdin.
module Calc

open System
open System.Globalization
open System.IO
open System.Text
open System.Text.RegularExpressions

exception CalcError of string

let inv = CultureInfo.InvariantCulture
let maxLen = 1000   // longer lines are a syntax error
let maxDepth = 100  // deeper nesting of ( unary-signs ^ is a syntax error

let evaluate (text: string) =
    let tokens = [| for m in Regex.Matches(text, @"[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]") -> m.Value |]
    let mutable pos = 0
    let mutable depth = 0
    let nest step =
        depth <- depth + step
        if depth > maxDepth then raise (CalcError "syntax")
    let peek () = if pos < tokens.Length then tokens.[pos] else ""
    let take () = let t = peek () in pos <- pos + 1; t

    let rec expr () = // + -
        let mutable v = term ()
        while peek () = "+" || peek () = "-" do
            v <- if take () = "+" then v + term () else v - term ()
        v
    and term () = // * / %
        let mutable v = unary ()
        while peek () = "*" || peek () = "/" || peek () = "%" do
            let op = take ()
            let r = unary ()
            v <-
                if op = "*" then v * r
                elif r = 0.0 then raise (CalcError "division by zero")
                elif op = "/" then v / r
                else v % r // F# % on floats has the sign of the dividend, like fmod
        v
    and unary () = // - +
        match peek () with
        | "-" | "+" as sign ->
            take () |> ignore
            nest 1
            let v = unary ()
            nest -1
            if sign = "-" then -v else v
        | _ -> power ()
    and power () = // ^ (right-associative)
        let b = primary ()
        if peek () <> "^" then b
        else
            take () |> ignore
            nest 1
            let e = unary ()
            nest -1
            let r = Math.Pow(b, e)
            if Double.IsFinite r then r else raise (CalcError "math")
    and primary () =
        let t = take ()
        if t = "(" then
            nest 1
            let v = expr ()
            if take () <> ")" then raise (CalcError "syntax")
            nest -1
            v
        elif Regex.IsMatch(t, @"^([0-9]+\.?[0-9]*|\.[0-9]+)$") then
            let v = Double.Parse(t, inv)
            if Double.IsInfinity v then raise (CalcError "math") // too big for a double
            v
        else raise (CalcError "syntax")

    // same output as C printf("%.12g")
    let format (v: float) =
        if v = 0.0 then "0"
        else
            let s = v.ToString("E11", inv) // d.dddddddddddE+ddd
            let e = s.IndexOf 'E'
            let exp = Int32.Parse(s.Substring(e + 1), inv)
            if exp < -4 || exp >= 12 then
                s.Substring(0, e).TrimEnd('0').TrimEnd('.') + "e" + (if exp < 0 then "-" else "+")
                + (abs exp).ToString("00")
            else
                let f = v.ToString("F" + string (11 - exp), inv)
                if f.Contains "." then f.TrimEnd('0').TrimEnd('.') else f

    try
        if text.Length > maxLen || not (Regex.IsMatch(text, @"^[0-9+\-*/%^(). \t]*\z")) then raise (CalcError "syntax")
        let v = expr ()
        if pos < tokens.Length then raise (CalcError "syntax")
        if not (Double.IsFinite v) then raise (CalcError "math")
        format v
    with CalcError e -> "Error: " + e

// Latin-1: one char per byte, so invalid UTF-8 cannot throw. Lines end at \n only; one trailing \r is dropped.
let readLine8859 (input: StreamReader) =
    let sb = StringBuilder()
    let mutable c = input.Read()
    if c < 0 then null
    else
        while c >= 0 && c <> 10 do
            sb.Append(char c) |> ignore
            c <- input.Read()
        if sb.Length > 0 && sb.[sb.Length - 1] = '\r' then sb.Length <- sb.Length - 1
        sb.ToString()

[<EntryPoint>]
let main args =
    let interactive = not Console.IsInputRedirected && not (Array.contains "--batch" args)
    if interactive then Console.Write("Calculator (F#). Type an expression, q to quit.\n> ")
    let input = new StreamReader(Console.OpenStandardInput(), Encoding.Latin1)
    let mutable go = true
    while go do
        match readLine8859 input with
        | null -> go <- false
        | line ->
            let w = line.Trim([| ' '; '\t' |])
            if interactive && List.contains w [ "q"; "quit"; "exit" ] then go <- false
            else
                if w <> "" then Console.Write(evaluate line + "\n")
                if interactive then Console.Write("> ")
    0
