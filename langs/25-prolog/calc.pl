% Basic calculator: REPL, or batch mode with --batch / piped stdin.
% The grammar is a DCG over a list of tokens; arithmetic uses IEEE floats.
:- initialization(main, main).
:- set_prolog_flag(float_overflow, infinity).
:- set_prolog_flag(float_zero_div, infinity).
:- set_prolog_flag(float_undefined, nan).

% ---------- tokens: numbers as num(Text), other non-space characters as atoms ----------

tokens([T|Ts]) --> blanks, token(T), !, tokens(Ts).
tokens([]) --> blanks.

token(num(N)) --> digits1(D), ( "." -> digits(F), { append(D, [0'.|F], N) } ; { N = D } ).
token(num([0'.|F])) --> ".", digits1(F).
token(C) --> [Code], { \+ blank_code(Code), atom_codes(C, [Code]) }.

digits1([D|T]) --> digit(D), digits(T).
digits([D|T]) --> digit(D), !, digits(T).
digits([]) --> [].
digit(D) --> [D], { between(0'0, 0'9, D) }.

blank_code(0' ).
blank_code(0'\t).

blanks --> [C], { blank_code(C) }, !, blanks.
blanks --> [].

% ---------- grammar: expr, term, unary, power, primary ----------

expr(D, V) --> term(D, L), expr_rest(D, L, V).
expr_rest(D, L, V) --> ['+'], !, term(D, R), { X is L + R }, expr_rest(D, X, V).
expr_rest(D, L, V) --> ['-'], !, term(D, R), { X is L - R }, expr_rest(D, X, V).
expr_rest(_, V, V) --> [].

term(D, V) --> unary(D, L), term_rest(D, L, V).
term_rest(D, L, V) --> [Op], { memberchk(Op, ['*', '/', '%']) }, !, unary(D, R),
    { apply_op(Op, L, R, X) }, term_rest(D, X, V).
term_rest(_, V, V) --> [].

% D is the nesting depth: open ( + unary signs + ^ operands being read
nest(D, D1) :- ( D < 100 -> D1 is D + 1 ; throw(calc(syntax)) ).

unary(D, V) --> ['-'], !, { nest(D, D1) }, unary(D1, X), { V is -X }.
unary(D, V) --> ['+'], !, { nest(D, D1) }, unary(D1, V).
unary(D, V) --> power(D, V).

power(D, V) --> primary(D, B),
    ( ['^'] -> { nest(D, D1) }, unary(D1, E), { pow_checked(B, E, V) } ; { V = B } ).

primary(D, V) --> ['('], !, { nest(D, D1) }, expr(D1, V), ( [')'] -> [] ; { throw(calc(syntax)) } ).
primary(_, V) --> [num(Codes)], !, { number_value(Codes, V) }.
primary(_, _) --> { throw(calc(syntax)) }.

number_value(Codes, V) :-          % "5." and ".5" are not Prolog number syntax
    ( last(Codes, 0'.) -> append(Codes, [0'0], C1) ; C1 = Codes ),
    ( C1 = [0'.|_] -> C2 = [0'0|C1] ; C2 = C1 ),
    number_codes(N, C2),
    V is float(N),
    ( finite(V) -> true ; throw(calc(math)) ).   % too big for a double

apply_op('*', L, R, X) :- !, X is L * R.
apply_op(_, _, R, _) :- R =:= 0, !, throw(calc('division by zero')).
apply_op('/', L, R, X) :- !, X is L / R.
apply_op('%', L, R, X) :- fmod(L, R, X).

% Exact remainder with the sign of the dividend, like C fmod:
% subtract |R|*2^K for K = n..0; every subtraction is exact.
fmod(X, Y, R) :-
    A is abs(X), B is abs(Y),
    (   \+ finite(A) -> R is nan
    ;   A < B -> R = X
    ;   top_power(B, A, 0, K), reduce(K, B, A, R0),
        ( X < 0 -> R is -R0 ; R = R0 )
    ).

top_power(B, A, K, N) :- B * 2.0 ** (K + 1) =< A, !, K1 is K + 1, top_power(B, A, K1, N).
top_power(_, _, K, K).

reduce(K, _, A, A) :- K < 0, !.
reduce(K, B, A, R) :-
    S is B * 2.0 ** K,
    ( A >= S -> A1 is A - S ; A1 = A ),
    K1 is K - 1, reduce(K1, B, A1, R).

pow_checked(B, E, V) :-
    catch(V is float(B ** E), _, throw(calc(math))),   % SWI gives integer 1 for X ** 0.0
    ( finite(V) -> true ; throw(calc(math)) ).

finite(V) :- float(V), float_class(V, C), memberchk(C, [zero, subnormal, normal]).

% ---------- evaluate one line ----------

evaluate(Codes, Out) :-
    catch(evaluate_(Codes, Out), calc(E), format(atom(Out), 'Error: ~w', [E])).

evaluate_(Codes, Out) :-
    ( ( length(Codes, Len), Len =< 1000, forall(member(C, Codes), allowed(C)) ) -> true
    ; throw(calc(syntax)) ),
    ( phrase(tokens(Ts), Codes) -> true ; throw(calc(syntax)) ),
    ( phrase(expr(0, V), Ts, []) -> true ; throw(calc(syntax)) ),
    ( finite(V) -> true ; throw(calc(math)) ),
    V0 is V + 0.0,                 % + 0.0 turns -0 into 0
    format(atom(Out), '~12g', [V0]).

allowed(C) :- between(0'0, 0'9, C), !.
allowed(C) :- memberchk(C, `+-*/%^(). \t`).

% ---------- main loop ----------

main :-
    set_stream(user_input, encoding(octet)),   % bytes, so invalid UTF-8 cannot raise an error
    current_prolog_flag(argv, Argv),
    ( memberchk('--batch', Argv) -> Interactive = false
    ; stream_property(user_input, tty(true)) -> Interactive = true
    ; Interactive = false ),
    ( Interactive == true -> format("Calculator (Prolog). Type an expression, q to quit.~n> "), flush_output ; true ),
    loop(Interactive).

loop(Interactive) :-
    read_line_to_codes(user_input, Raw, []),      % keeps the line terminator
    (   Raw == [] -> true
    ;   ( append(L1, [0'\n], Raw) -> true ; L1 = Raw ),
        ( append(Line, [0'\r], L1) -> true ; Line = L1 ),
        (   Interactive == true, string_codes(S0, Line), split_string(S0, "", " \t", [S]),
            memberchk(S, ["q", "quit", "exit"]) -> true
        ;   ( forall(member(C, Line), blank_code(C)) -> true
            ; evaluate(Line, Out), writeln(Out) ),
            ( Interactive == true -> write('> '), flush_output ; true ),
            loop(Interactive)
        )
    ).
