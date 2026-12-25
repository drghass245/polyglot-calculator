(* Basic calculator: REPL, or batch mode with --batch / piped stdin. *)

exception Calc_error of string

let max_len = 1000 (* longer lines are a syntax error *)
let max_depth = 100 (* deeper nesting of ( unary-signs ^ is a syntax error *)
let allowed c = (c >= '0' && c <= '9') || String.contains "+-*/%^(). \t" c

let evaluate text =
  let n = String.length text in
  let p = ref 0 in
  let depth = ref 0 in
  let nest step =
    depth := !depth + step;
    if !depth > max_depth then raise (Calc_error "syntax")
  in
  let is_digit i = i < n && text.[i] >= '0' && text.[i] <= '9' in
  let rec peek () =
    if !p < n && (text.[!p] = ' ' || text.[!p] = '\t' ) then (incr p; peek ())
    else if !p < n then text.[!p] else '\000'
  in
  let rec expr () = (* + - *)
    let v = ref (term ()) in
    let continue = ref true in
    while !continue do
      match peek () with
      | '+' -> incr p; v := !v +. term ()
      | '-' -> incr p; v := !v -. term ()
      | _ -> continue := false
    done;
    !v
  and term () = (* * / % *)
    let v = ref (unary ()) in
    let continue = ref true in
    while !continue do
      match peek () with
      | ('*' | '/' | '%') as op ->
        incr p;
        let r = unary () in
        if op = '*' then v := !v *. r
        else if r = 0. then raise (Calc_error "division by zero")
        else if op = '/' then v := !v /. r
        else v := Float.rem !v r (* sign of the dividend, like C fmod *)
      | _ -> continue := false
    done;
    !v
  and unary () = (* - + *)
    match peek () with
    | '-' -> incr p; nest 1; let v = unary () in nest (-1); -. v
    | '+' -> incr p; nest 1; let v = unary () in nest (-1); v
    | _ -> power ()
  and power () = (* ^ (right-associative) *)
    let base = primary () in
    if peek () <> '^' then base
    else begin
      incr p;
      nest 1;
      let e = unary () in
      nest (-1);
      let r = base ** e in
      if Float.is_finite r then r else raise (Calc_error "math")
    end
  and primary () =
    let c = peek () in
    if c = '(' then begin
      incr p;
      nest 1;
      let v = expr () in
      if peek () <> ')' then raise (Calc_error "syntax");
      incr p;
      nest (-1);
      v
    end
    else if is_digit !p || (c = '.' && is_digit (!p + 1)) then begin
      let start = !p in
      while is_digit !p do incr p done;
      if !p < n && text.[!p] = '.' then incr p;
      while is_digit !p do incr p done;
      let v = float_of_string (String.sub text start (!p - start)) in
      if Float.abs v = Float.infinity then raise (Calc_error "math");
      v
    end
    else raise (Calc_error "syntax")
  in
  if n > max_len || not (String.for_all allowed text) then "Error: syntax" else
  try
    let v = expr () in
    if peek () <> '\000' then raise (Calc_error "syntax");
    if not (Float.is_finite v) then raise (Calc_error "math");
    Printf.sprintf "%.12g" (v +. 0.) (* +. 0. turns -0 into 0 *)
  with Calc_error e -> "Error: " ^ e

let () =
  let interactive = Unix.isatty Unix.stdin && not (Array.mem "--batch" Sys.argv) in
  if interactive then print_string "Calculator (OCaml). Type an expression, q to quit.\n> ";
  flush stdout;
  set_binary_mode_in stdin true;
  try
    while true do
      let line = input_line stdin in
      let n = String.length line in
      let line = if n > 0 && line.[n - 1] = '\r' then String.sub line 0 (n - 1) else line in
      let w = String.trim line in
      if interactive && List.mem w [ "q"; "quit"; "exit" ] then raise End_of_file;
      if String.exists (fun c -> c <> ' ' && c <> '\t') line then print_endline (evaluate line);
      if interactive then print_string "> ";
      flush stdout
    done
  with End_of_file -> ()
