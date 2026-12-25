(* Basic calculator in Standard ML (Poly/ML): REPL, or batch mode with --batch.
   The output digits use exact IntInf arithmetic on the double's mantissa and exponent. *)

exception Calc of string

val maxLen = 1000   (* longer lines are a syntax error *)
val maxDepth = 100  (* deeper nesting of ( unary-signs ^ is a syntax error *)
val depth = ref 0
fun nest step = (depth := !depth + step; if !depth > maxDepth then raise Calc "syntax" else ())
fun allowed c = Char.isDigit c orelse Char.contains "+-*/%^(). \t" c

fun tokenize s =
  let
    val n = size s
    fun dig i = i < n andalso Char.isDigit (String.sub (s, i))
    fun skipDigits i = if dig i then skipDigits (i + 1) else i
    fun go i acc =
      if i >= n then rev acc
      else
        let val c = String.sub (s, i) in
          if c = #" " orelse c = #"\t" then go (i + 1) acc
          else if dig i orelse (c = #"." andalso dig (i + 1)) then
            let
              val j = skipDigits i
              val j = if j < n andalso String.sub (s, j) = #"." then skipDigits (j + 1) else j
            in go j (String.substring (s, i, j - i) :: acc) end
          else go (i + 1) (String.str c :: acc)
        end
  in go 0 [] end

(* exact remainder with the sign of the dividend, like C fmod: subtract |y|*2^k for k = n..0 *)
fun fmod (x, y) =
  let
    val a = Real.abs x and b = Real.abs y
    fun top k = if b * Math.pow (2.0, real (k + 1)) <= a then top (k + 1) else k
    fun reduce (k, a) =
      if k < 0 then a
      else let val s = b * Math.pow (2.0, real k)
           in reduce (k - 1, if a >= s then a - s else a) end
  in
    if not (Real.isFinite a) then 0.0 / 0.0
    else if a < b then x
    else let val r = reduce (top 0, a) in if x < 0.0 then ~r else r end
  end

(* digits [. digits] as the exact fraction num/den, rounded once to the nearest double
   (Poly/ML's Real.fromString is not always correctly rounded) *)
fun parseNumber t =
  let
    val (a, b) = Substring.splitl (fn c => c <> #".") (Substring.full t)
    val frac = Substring.string (Substring.dropl (fn c => c = #".") b)
    val num = valOf (IntInf.fromString ("0" ^ Substring.string a ^ frac))
    val den = IntInf.pow (10, size frac)
    (* find s with 2^52 <= num * 2^s / den < 2^53, then round that quotient half to even *)
    fun bits x = if x = 0 then 0 else 1 + bits (IntInf.div (x, 2))
    fun quotient s =
      let
        val n = if s >= 0 then num * IntInf.pow (2, s) else num
        val d = if s < 0 then den * IntInf.pow (2, ~s) else den
      in (IntInf.div (n, d), IntInf.mod (n, d), d) end
    fun fix s =
      let val (q, _, _) = quotient s in
        if q >= IntInf.pow (2, 53) then fix (s - 1) else if q < IntInf.pow (2, 52) then fix (s + 1) else s
      end
  in
    if num = 0 then 0.0
    else
      let
        val s = fix (53 - bits num + bits den)
        val (q, r, d) = quotient s
        val q = if 2 * r > d orelse (2 * r = d andalso IntInf.mod (q, 2) = 1) then q + 1 else q
      in Real.fromManExp {man = Real.fromLargeInt q, exp = ~s} end
  end

fun expr ts = (* + - *)
  let
    fun go (v, "+" :: rest) = let val (r, rest) = term rest in go (v + r, rest) end
      | go (v, "-" :: rest) = let val (r, rest) = term rest in go (v - r, rest) end
      | go done = done
  in go (term ts) end

and term ts = (* * / % *)
  let
    fun go (v, op' :: rest) =
          if op' = "*" orelse op' = "/" orelse op' = "%" then
            let
              val (r, rest) = unary rest
              val x = if op' = "*" then v * r
                      else if Real.== (r, 0.0) then raise Calc "division by zero"
                      else if op' = "/" then v / r
                      else fmod (v, r)
            in go (x, rest) end
          else (v, op' :: rest)
      | go done = done
  in go (unary ts) end

and unary ("-" :: rest) = (nest 1; let val (v, r) = unary rest in (nest ~1; (~v, r)) end)
  | unary ("+" :: rest) = (nest 1; let val (v, r) = unary rest in (nest ~1; (v, r)) end)
  | unary ts = power ts

and power ts = (* ^ (right-associative) *)
  let val (b, rest) = primary ts in
    case rest of
      "^" :: rest =>
        let
          val _ = nest 1
          val (e, rest) = unary rest
          val _ = nest ~1
          val r = Math.pow (b, e)
        in
          if Real.isFinite r then (r, rest) else raise Calc "math"
        end
    | _ => (b, rest)
  end

and primary ("(" :: rest) =
      (nest 1;
       case expr rest of
         (v, ")" :: rest) => (nest ~1; (v, rest))
       | _ => raise Calc "syntax")
  | primary (t :: rest) =
      if String.size t > 0 andalso (Char.isDigit (String.sub (t, 0)) orelse String.size t > 1
                                    andalso String.sub (t, 0) = #".")
      then (let val v = parseNumber t
            in if Real.isFinite v then (v, rest) else raise Calc "math" end) (* too big for a double *)
      else raise Calc "syntax"
  | primary [] = raise Calc "syntax"

(* same output as C printf("%.12g"): exact digits of the double, rounded half to even *)
fun format12 v =
  if Real.== (v, 0.0) then "0"
  else
    let
      (* |v| = m * 2^e2 exactly: double until the value is a whole number (doubling is exact;
         Poly/ML's Real.toManExp can be off in the last bit) *)
      fun decompose (y, k) =
        if Real.== (y, Real.realFloor y) then (Real.toLargeInt IEEEReal.TO_ZERO y, ~k)
        else decompose (y * 2.0, k + 1)
      val (m, e2) = decompose (Real.abs v, 0)
      fun pow10 k = IntInf.pow (10, k)
      fun pow2 k = IntInf.pow (2, k)
      (* round(m * 2^e2 * 10^s) with ties to even, as an exact fraction num/den *)
      fun scaled s =
        let
          val num = m * (if e2 > 0 then pow2 e2 else 1) * (if s > 0 then pow10 s else 1)
          val den = (if e2 < 0 then pow2 (~e2) else 1) * (if s < 0 then pow10 (~s) else 1)
          val q = IntInf.div (num, den) and r = IntInf.mod (num, den)
        in
          if 2 * r > den orelse (2 * r = den andalso IntInf.mod (q, 2) = 1) then q + 1 else q
        end
      fun fix e =
        let val n = scaled (11 - e) in
          if n >= pow10 12 then fix (e + 1) else if n < pow10 11 then fix (e - 1) else (e, n)
        end
      val (e, n) = fix (Real.floor (Math.log10 (Real.abs v)))
      fun trim s = if size s > 1 andalso String.sub (s, size s - 1) = #"0"
                   then trim (String.substring (s, 0, size s - 1)) else s
      val d = trim (IntInf.toString n)
      val sign = if v < 0.0 then "-" else ""
      fun zeros k = CharVector.tabulate (k, fn _ => #"0")
      val ae = Int.abs e
    in
      sign ^
      (if e < ~4 orelse e >= 12 then
         String.substring (d, 0, 1) ^ (if size d > 1 then "." ^ String.extract (d, 1, NONE) else "")
         ^ "e" ^ (if e < 0 then "-" else "+") ^ (if ae < 10 then "0" else "") ^ Int.toString ae
       else if e < 0 then "0." ^ zeros (~e - 1) ^ d
       else if size d <= e + 1 then d ^ zeros (e + 1 - size d)
       else String.substring (d, 0, e + 1) ^ "." ^ String.extract (d, e + 1, NONE))
    end

fun evaluate line =
  (if size line > maxLen orelse not (CharVector.all allowed line) then raise Calc "syntax" else ();
   depth := 0;
   case expr (tokenize line) of
     (v, []) => if Real.isFinite v then format12 v else "Error: math"
   | _ => "Error: syntax")
  handle Calc e => "Error: " ^ e

fun main () =
  let
    val interactive = not (List.exists (fn a => a = "--batch") (CommandLine.arguments ()))
    fun prompt () = if interactive then (print "> "; TextIO.flushOut TextIO.stdOut) else ()
    fun loop () =
      case TextIO.inputLine TextIO.stdIn of
        NONE => ()
      | SOME raw =>
          let
            val s1 = if String.isSuffix "\n" raw then String.substring (raw, 0, size raw - 1) else raw
            val line = if String.isSuffix "\r" s1 then String.substring (s1, 0, size s1 - 1) else s1
            val w = String.translate (fn c => if c = #" " orelse c = #"\t" then "" else String.str c) line
          in
            if interactive andalso (w = "q" orelse w = "quit" orelse w = "exit") then ()
            else (if w <> "" then print (evaluate line ^ "\n") else (); prompt (); loop ())
          end
  in
    if interactive then print "Calculator (Standard ML). Type an expression, q to quit.\n" else ();
    prompt ();
    loop ()
  end

val _ = main ();
