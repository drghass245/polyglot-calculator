# Basic calculator: REPL, or batch mode with --batch.
# Output digits are exact: the double is decomposed into its bits and expanded with bignums.
defmodule Calc do
  import Bitwise

  @max_len 1000    # longer lines are a syntax error
  @max_depth 100   # deeper nesting of ( unary-signs ^ is a syntax error

  # line is a binary with one byte per input byte
  def evaluate(line) do
    if byte_size(line) > @max_len or not Regex.match?(~r/\A[0-9+\-*\/%^(). \t]*\z/, line), do: throw(:syntax)

    case expr(tokenize(line), 0) do
      {v, []} -> format12(v)
      _ -> throw(:syntax)
    end
  rescue
    ArithmeticError -> "Error: math"   # float overflow
  catch
    :syntax -> "Error: syntax"
    :divzero -> "Error: division by zero"
    :math -> "Error: math"
  end

  # d is the current nesting depth: open ( + unary signs + ^ operands being read
  defp nest(d) when d >= @max_depth, do: throw(:syntax)
  defp nest(d), do: d + 1

  # ---------- tokens ----------

  defp tokenize(s), do: Regex.scan(~r/[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]/, s) |> List.flatten()

  # ---------- grammar ----------

  defp expr(ts, d), do: expr_rest(term(ts, d), d)
  defp expr_rest({v, ["+" | rest]}, d), do: (fn {r, rest2} -> expr_rest({v + r, rest2}, d) end).(term(rest, d))
  defp expr_rest({v, ["-" | rest]}, d), do: (fn {r, rest2} -> expr_rest({v - r, rest2}, d) end).(term(rest, d))
  defp expr_rest(done, _d), do: done

  defp term(ts, d), do: term_rest(unary(ts, d), d)

  defp term_rest({v, [op | rest]}, d) when op in ["*", "/", "%"] do
    {r, rest2} = unary(rest, d)

    x =
      cond do
        op == "*" -> v * r
        r == 0 -> throw(:divzero)
        op == "/" -> v / r
        true -> :math.fmod(v, r)   # sign of the dividend
      end

    term_rest({x, rest2}, d)
  end

  defp term_rest(done, _d), do: done

  defp unary(["-" | rest], d), do: (fn {v, r} -> {-v, r} end).(unary(rest, nest(d)))
  defp unary(["+" | rest], d), do: unary(rest, nest(d))
  defp unary(ts, d), do: power(ts, d)

  defp power(ts, d) do
    case primary(ts, d) do
      {b, ["^" | rest]} ->
        {e, rest2} = unary(rest, nest(d))

        r =
          try do
            :math.pow(b, e)
          rescue
            ArithmeticError -> throw(:math)
          end

        {r * 1.0, rest2}

      done ->
        done
    end
  end

  defp primary(["(" | rest], d) do
    case expr(rest, nest(d)) do
      {v, [")" | rest2]} -> {v, rest2}
      _ -> throw(:syntax)
    end
  end

  defp primary([t | rest], _d) do
    if Regex.match?(~r/^(\d+\.?\d*|\.\d+)$/, t) do
      # digits as the exact fraction n / 10^k, converted once to the nearest double
      [int, frac] = String.split(t <> if(String.contains?(t, "."), do: "", else: "."), ".")
      n = String.to_integer("0" <> int <> frac)
      {from_ratio(n, Integer.pow(10, String.length(frac))), rest}  # too big raises ArithmeticError
    else
      throw(:syntax)
    end
  end

  defp primary(_, _d), do: throw(:syntax)

  # nearest double to n / d, rounding half to even
  defp from_ratio(0, _), do: 0.0

  defp from_ratio(n, d) do
    s = fix_shift(n, d, 53 - bits(n) + bits(d))
    {q, r, den} = shifted(n, d, s)
    q = if 2 * r > den or (2 * r == den and rem(q, 2) == 1), do: q + 1, else: q
    q * :math.pow(2, -s)
  end

  defp shifted(n, d, s) when s >= 0, do: {div(n <<< s, d), rem(n <<< s, d), d}
  defp shifted(n, d, s), do: {div(n, d <<< -s), rem(n, d <<< -s), d <<< -s}

  defp fix_shift(n, d, s) do
    {q, _, _} = shifted(n, d, s)

    cond do
      q >= 1 <<< 53 -> fix_shift(n, d, s - 1)
      q < 1 <<< 52 -> fix_shift(n, d, s + 1)
      true -> s
    end
  end

  defp bits(0), do: 0
  defp bits(x), do: 1 + bits(x >>> 1)

  # ---------- output like C printf("%.12g") ----------

  def format12(v) when v == 0, do: "0"

  def format12(v) do
    <<_::1, exp::11, frac::52>> = <<v::float>>
    {m, e2} = if exp == 0, do: {frac, -1074}, else: {frac ||| 1 <<< 52, exp - 1075}
    {num, den} = if e2 >= 0, do: {m <<< e2, 1}, else: {m, 1 <<< -e2}
    {e, digits} = fix_digits(num, den, floor(:math.log10(abs(v))))
    d = digits |> Integer.to_string() |> String.trim_trailing("0")
    if(v < 0, do: "-", else: "") <> layout(d, e)
  end

  defp fix_digits(num, den, e) do
    s = 11 - e
    {n1, d1} = if s >= 0, do: {num * Integer.pow(10, s), den}, else: {num, den * Integer.pow(10, -s)}
    q = div(n1, d1)
    r = rem(n1, d1)
    q = if 2 * r > d1 or (2 * r == d1 and rem(q, 2) == 1), do: q + 1, else: q

    cond do
      q >= 1_000_000_000_000 -> fix_digits(num, den, e + 1)
      q < 100_000_000_000 -> fix_digits(num, den, e - 1)
      true -> {e, q}
    end
  end

  defp layout(d, e) when e < -4 or e >= 12 do
    {first, rest} = String.split_at(d, 1)
    mant = if rest == "", do: first, else: first <> "." <> rest
    a = abs(e)
    mant <> "e" <> if(e < 0, do: "-", else: "+") <> if(a < 10, do: "0", else: "") <> Integer.to_string(a)
  end

  defp layout(d, e) when e < 0, do: "0." <> String.duplicate("0", -e - 1) <> d
  defp layout(d, e) when byte_size(d) <= e + 1, do: d <> String.duplicate("0", e + 1 - byte_size(d))
  defp layout(d, e), do: (fn {a, b} -> a <> "." <> b end).(String.split_at(d, e + 1))

  # ---------- main loop ----------

  def main(args) do
    interactive = "--batch" not in args
    if interactive, do: IO.puts("Calculator (Elixir). Type an expression, q to quit.")
    loop(interactive)
  end

  # IO.gets returns a binary even for invalid UTF-8; evaluate/1 works on its bytes
  defp loop(interactive) do
    case IO.gets(if interactive, do: "> ", else: "") do
      :eof ->
        :ok

      {:error, _} ->
        :ok

      raw ->
        line = raw |> chomp("\n") |> chomp("\r")
        blank = Regex.match?(~r/\A[ \t]*\z/, line)

        unless interactive and line in ["q", "quit", "exit"] do
          unless blank, do: IO.puts(evaluate(line))
          loop(interactive)
        end
    end
  end

  # drop one trailing suffix (String.trim_trailing would drop all of them)
  defp chomp(s, suffix), do: if(String.ends_with?(s, suffix), do: binary_part(s, 0, byte_size(s) - byte_size(suffix)), else: s)
end

Calc.main(System.argv())
