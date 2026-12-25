#!/usr/bin/env escript
%% Basic calculator: REPL, or batch mode with --batch.
%% The parser works on a token list and returns {Value, Rest}; errors are thrown.
%% Output digits are exact: the double is decomposed into its bits and expanded with bignums.
-module(calc).
-export([main/1]).

-define(MAX_LEN, 1000).   % longer lines are a syntax error
-define(MAX_DEPTH, 100).  % deeper nesting of ( unary-signs ^ is a syntax error

main(Args) ->
    Interactive = not lists:member("--batch", Args),
    case Interactive of
        true -> io:put_chars("Calculator (Erlang). Type an expression, q to quit.\n");
        false -> ok
    end,
    loop(Interactive).

loop(Interactive) ->
    Prompt = case Interactive of true -> "> "; false -> "" end,
    case io:get_line(Prompt) of
        eof -> ok;
        {error, _} -> ok;
        Line0 ->
            Line = chomp($\r, chomp($\n, Line0)),
            case Interactive andalso lists:member(Line, ["q", "quit", "exit"]) of
                true -> ok;
                false ->
                    case lists:all(fun(C) -> C =:= $\s orelse C =:= $\t end, Line) of
                        true -> ok;
                        false -> io:put_chars([evaluate(Line), "\n"])
                    end,
                    loop(Interactive)
            end
    end.

%% drop one trailing character C
chomp(C, S) ->
    case lists:reverse(S) of
        [C | R] -> lists:reverse(R);
        _ -> S
    end.

%% one Latin-1 character per input byte is expected; anything else is rejected here
allowed(C) -> (C >= $0 andalso C =< $9) orelse lists:member(C, "+-*/%^(). \t").

%% D is the nesting depth: open ( + unary signs + ^ operands being read
nest(D) when D >= ?MAX_DEPTH -> throw(syntax);
nest(D) -> D + 1.

evaluate(Line) ->
    try
        case length(Line) > ?MAX_LEN orelse not lists:all(fun allowed/1, Line) of
            true -> throw(syntax);
            false -> ok
        end,
        case expr(tokenize(Line), 0) of
            {V, []} -> format12(V);
            _ -> throw(syntax)
        end
    catch
        throw:syntax -> "Error: syntax";
        throw:divzero -> "Error: division by zero";
        throw:math -> "Error: math";
        error:badarith -> "Error: math"            % float overflow
    end.

%% ---------- tokens ----------

tokenize([]) -> [];
tokenize([C | Rest]) when C =:= $\s; C =:= $\t -> tokenize(Rest);
tokenize([C | _] = S) when C >= $0, C =< $9 -> number(S);
tokenize([$., D | _] = S) when D >= $0, D =< $9 -> number(S);
tokenize([C | Rest]) -> [[C] | tokenize(Rest)].

number(S) ->
    {Int, R1} = lists:splitwith(fun is_digit/1, S),
    {Num, R3} = case R1 of
                    [$. | R2] -> {Frac, R3a} = lists:splitwith(fun is_digit/1, R2),
                                 {{Int, Frac}, R3a};
                    _ -> {{Int, ""}, R1}
                end,
    [{num, Num} | tokenize(R3)].

is_digit(C) -> C >= $0 andalso C =< $9.

%% ---------- grammar ----------

expr(Ts, D) -> expr_rest(term(Ts, D), D).
expr_rest({V, ["+" | Rest]}, D) -> {R, Rest2} = term(Rest, D), expr_rest({V + R, Rest2}, D);
expr_rest({V, ["-" | Rest]}, D) -> {R, Rest2} = term(Rest, D), expr_rest({V - R, Rest2}, D);
expr_rest(Done, _) -> Done.

term(Ts, D) -> term_rest(unary(Ts, D), D).
term_rest({V, [Op | Rest]}, D) when Op =:= "*"; Op =:= "/"; Op =:= "%" ->
    {R, Rest2} = unary(Rest, D),
    X = if
            Op =:= "*" -> V * R;
            R == 0 -> throw(divzero);
            Op =:= "/" -> V / R;
            true -> math:fmod(V, R)                % sign of the dividend
        end,
    term_rest({X, Rest2}, D);
term_rest(Done, _) -> Done.

unary(["-" | Rest], D) -> {V, R} = unary(Rest, nest(D)), {-V, R};
unary(["+" | Rest], D) -> unary(Rest, nest(D));
unary(Ts, D) -> power(Ts, D).

power(Ts, D) ->
    case primary(Ts, D) of
        {B, ["^" | Rest]} ->
            {E, Rest2} = unary(Rest, nest(D)),
            R = try math:pow(B, E) catch error:_ -> throw(math) end,
            {float(R), Rest2};
        Done -> Done
    end.

primary(["(" | Rest], D) ->
    case expr(Rest, nest(D)) of
        {V, [")" | Rest2]} -> {V, Rest2};
        _ -> throw(syntax)
    end;
primary([{num, {Int, Frac}} | Rest], _) ->
    %% digits as the exact fraction N / 10^k, converted once to the nearest double
    N = list_to_integer("0" ++ Int ++ Frac),
    {float_from_ratio(N, pow10(length(Frac))), Rest};  % too big: badarith, see evaluate/1
primary(_, _) -> throw(syntax).

pow10(K) -> pow10(K, 1).
pow10(0, A) -> A;
pow10(K, A) -> pow10(K - 1, A * 10).

%% nearest double to N / D (N >= 0, D > 0), rounding half to even
float_from_ratio(0, _) -> 0.0;
float_from_ratio(N, D) ->
    S0 = 53 - bits(N) + bits(D),
    S = fix_shift(N, D, S0),
    {Q, R, Den} = shifted(N, D, S),
    Q2 = case 2 * R > Den orelse (2 * R =:= Den andalso Q rem 2 =:= 1) of
             true -> Q + 1;
             false -> Q
         end,
    Q2 * math:pow(2, -S).

shifted(N, D, S) when S >= 0 -> Den = D, Num = N bsl S, {Num div Den, Num rem Den, Den};
shifted(N, D, S) -> Den = D bsl (-S), {N div Den, N rem Den, Den}.

fix_shift(N, D, S) ->
    {Q, _, _} = shifted(N, D, S),
    if
        Q >= 1 bsl 53 -> fix_shift(N, D, S - 1);
        Q < 1 bsl 52 -> fix_shift(N, D, S + 1);
        true -> S
    end.

bits(0) -> 0;
bits(X) -> 1 + bits(X bsr 1).

%% ---------- output like C printf("%.12g") ----------

format12(V) when V == 0 -> "0";
format12(V) ->
    <<_:1, Exp:11, Frac:52>> = <<V/float>>,
    {M, E2} = case Exp of
                  0 -> {Frac, -1074};
                  _ -> {Frac bor (1 bsl 52), Exp - 1075}
              end,
    {Num, Den} = case E2 >= 0 of
                     true -> {M bsl E2, 1};
                     false -> {M, 1 bsl (-E2)}
                 end,
    E0 = floor(math:log10(abs(V))),
    {E, Digits} = fix_digits(Num, Den, E0),
    D = string:trim(integer_to_list(Digits), trailing, "0"),
    Sign = case V < 0 of true -> "-"; false -> "" end,
    Sign ++ layout(D, E).

%% round(Num/Den * 10^(11-E)) half to even, adjusting E until it has 12 digits
fix_digits(Num, Den, E) ->
    S = 11 - E,
    {N1, D1} = case S >= 0 of
                   true -> {Num * pow10(S), Den};
                   false -> {Num, Den * pow10(-S)}
               end,
    Q = N1 div D1, R = N1 rem D1,
    Q2 = case 2 * R > D1 orelse (2 * R =:= D1 andalso Q rem 2 =:= 1) of
             true -> Q + 1;
             false -> Q
         end,
    if
        Q2 >= 1000000000000 -> fix_digits(Num, Den, E + 1);
        Q2 < 100000000000 -> fix_digits(Num, Den, E - 1);
        true -> {E, Q2}
    end.

layout(D, E) when E < -4; E >= 12 ->
    Mant = case D of [C] -> [C]; [C | T] -> [C, $. | T] end,
    Sign = case E < 0 of true -> "-"; false -> "+" end,
    Abs = abs(E),
    Mant ++ "e" ++ Sign ++ (case Abs < 10 of true -> "0"; false -> "" end) ++ integer_to_list(Abs);
layout(D, E) when E < 0 -> "0." ++ lists:duplicate(-E - 1, $0) ++ D;
layout(D, E) when length(D) =< E + 1 -> D ++ lists:duplicate(E + 1 - length(D), $0);
layout(D, E) -> {A, B} = lists:split(E + 1, D), A ++ "." ++ B.
