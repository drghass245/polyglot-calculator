{ Basic calculator: REPL, or batch mode with --batch / piped stdin. }
program Calc;

{$mode objfpc}{$H+}

uses SysUtils, Math;

type
  ECalc = class(Exception);

const
  MaxLen = 1000;   { longer lines are a syntax error }
  MaxDepth = 100;  { deeper nesting is a syntax error }

var
  S: string;    { expression being parsed }
  P: Integer;   { current position in S }
  Depth: Integer;  { open ( + unary signs + pending ^ }

procedure Nest(Step: Integer);
begin
  Depth := Depth + Step;
  if Depth > MaxDepth then raise ECalc.Create('syntax');
end;

function Peek: Char;
begin
  while (P <= Length(S)) and (S[P] in [' ', #9, #13]) do Inc(P);
  if P <= Length(S) then Result := S[P] else Result := #0;
end;

function IsDigit(I: Integer): Boolean;
begin
  Result := (I <= Length(S)) and (S[I] in ['0'..'9']);
end;

{ Exact remainder with the sign of the dividend, like C fmod (Math.FMod computes
  a - b*Int(a/b) and loses precision): subtract |y|*2^k for k = n..0; every step is exact. }
function ExactFMod(X, Y: Double): Double;
var
  A, B: Double;
  K, I: Integer;
begin
  A := Abs(X);
  B := Abs(Y);
  if IsNan(A) or IsInfinite(A) then Exit(NaN);
  if A < B then Exit(X);
  K := 0;
  while B * IntPower(2, K + 1) <= A do Inc(K);
  for I := K downto 0 do
    if A >= B * IntPower(2, I) then A := A - B * IntPower(2, I);
  if X < 0 then Result := -A else Result := A;
end;

function Expr: Double; forward;
function Unary: Double; forward;

{ Value of a literal of digits and at most one '.'. The conversion routines reject long
  strings, so pass at most 25 significant digits and a decimal exponent instead. }
function ParseNumber(const T: string): Double;
var
  Fs: TFormatSettings;
  Dot, Frac: Integer;
  Digits, Kept: string;
begin
  Dot := Pos('.', T);
  if Dot = 0 then
  begin
    Digits := T;
    Frac := 0;
  end
  else
  begin
    Digits := Copy(T, 1, Dot - 1) + Copy(T, Dot + 1, MaxInt);
    Frac := Length(T) - Dot;
  end;
  while (Digits <> '') and (Digits[1] = '0') do Delete(Digits, 1, 1);
  if Digits = '' then Exit(0);
  Kept := Copy(Digits, 1, 25);
  Fs := DefaultFormatSettings;
  Fs.DecimalSeparator := '.';
  Result := StrToFloat(Kept + 'E' + IntToStr(Length(Digits) - Length(Kept) - Frac), Fs);
end;

function Primary: Double;
var
  Start: Integer;
begin
  if Peek = '(' then
  begin
    Inc(P);
    Nest(1);
    Result := Expr;
    if Peek <> ')' then raise ECalc.Create('syntax');
    Inc(P);
    Nest(-1);
  end
  else if IsDigit(P) or ((Peek = '.') and IsDigit(P + 1)) then
  begin
    Start := P;
    while IsDigit(P) do Inc(P);
    if (P <= Length(S)) and (S[P] = '.') then Inc(P);
    while IsDigit(P) do Inc(P);
    Result := ParseNumber(Copy(S, Start, P - Start));
    if IsInfinite(Result) then raise ECalc.Create('math'); { too big for a double }
  end
  else
    raise ECalc.Create('syntax');
end;

function Power: Double; { ^ (right-associative) }
var
  E: Double;
begin
  Result := Primary;
  if Peek <> '^' then Exit;
  Inc(P);
  Nest(1);
  E := Unary;
  Nest(-1);
  if (Result < 0) and (Frac(E) <> 0) then raise ECalc.Create('math');
  if (Result = 0) and (E < 0) then raise ECalc.Create('math');
  Result := Math.Power(Result, E);
  if IsNan(Result) or IsInfinite(Result) then raise ECalc.Create('math');
end;

function Unary: Double; { - + }
begin
  { inside Unary the bare name means its result variable, so recursive calls need () }
  if Peek = '-' then begin Inc(P); Nest(1); Result := -Unary(); Nest(-1); end
  else if Peek = '+' then begin Inc(P); Nest(1); Result := Unary(); Nest(-1); end
  else Result := Power;
end;

function Term: Double; { * / % }
var
  C: Char;
  R: Double;
begin
  Result := Unary;
  while Peek in ['*', '/', '%'] do
  begin
    C := Peek;
    Inc(P);
    R := Unary;
    if C = '*' then Result := Result * R
    else if R = 0 then raise ECalc.Create('division by zero')
    else if C = '/' then Result := Result / R
    else Result := ExactFMod(Result, R);
  end;
end;

function Expr: Double; { + - }
var
  C: Char;
begin
  Result := Term;
  while Peek in ['+', '-'] do
  begin
    C := Peek;
    Inc(P);
    if C = '+' then Result := Result + Term else Result := Result - Term;
  end;
end;

{ Exact decimal digits of a double. Value = M * 2^E2, so it is M * 2^E2 (E2 >= 0) or
  M * 5^-E2 / 10^-E2 (E2 < 0): both are whole numbers computed in a small big-number type
  (base 10^9 limbs, least significant first). FloatToStrF is not exact on win64. }
type
  TBig = array of LongWord;

procedure BigMulSmall(var A: TBig; F: LongWord);
var
  I: Integer;
  Carry, T: QWord;
begin
  Carry := 0;
  for I := 0 to High(A) do
  begin
    T := QWord(A[I]) * F + Carry;
    A[I] := T mod 1000000000;
    Carry := T div 1000000000;
  end;
  while Carry > 0 do
  begin
    SetLength(A, Length(A) + 1);
    A[High(A)] := Carry mod 1000000000;
    Carry := Carry div 1000000000;
  end;
end;

function BigToStr(const A: TBig): string;
var
  I: Integer;
begin
  Result := IntToStr(A[High(A)]);
  for I := High(A) - 1 downto 0 do Result := Result + Format('%.9d', [A[I]]);
end;

{ Same output as C printf("%.12g"): exact digits, rounded to 12, ties to even. }
function Format12(V: Double): string;
var
  Bits: QWord;
  M: QWord;
  E2, Ex, I: Integer;
  Big: TBig;
  Digits, D, Rest, Half: string;
  Head: Int64;
begin
  if V = 0 then Exit('0');
  Bits := PQWord(@V)^ and $7FFFFFFFFFFFFFFF;
  M := Bits and $FFFFFFFFFFFFF;
  E2 := Integer(Bits shr 52);
  if E2 = 0 then E2 := -1074 else begin M := M or (QWord(1) shl 52); E2 := E2 - 1075; end;
  SetLength(Big, 2);
  Big[0] := M mod 1000000000;
  Big[1] := M div 1000000000;
  if Big[1] = 0 then SetLength(Big, 1);
  if E2 >= 0 then
    for I := 1 to E2 do BigMulSmall(Big, 2)
  else
    for I := 1 to -E2 do BigMulSmall(Big, 5);
  Digits := BigToStr(Big);
  Ex := Length(Digits) - 1;
  if E2 < 0 then Ex := Ex + E2;
  if Length(Digits) > 12 then
  begin
    Head := StrToInt64(Copy(Digits, 1, 12));
    Rest := Copy(Digits, 13, MaxInt);
    Half := '5' + StringOfChar('0', Length(Rest) - 1);
    if (Rest > Half) or ((Rest = Half) and Odd(Head)) then Inc(Head);
    if Head >= 1000000000000 then begin Head := Head div 10; Inc(Ex); end;
    D := IntToStr(Head);
  end
  else
    D := Digits;
  while (Length(D) > 1) and (D[Length(D)] = '0') do Delete(D, Length(D), 1);
  if V < 0 then Result := '-' else Result := '';
  if (Ex < -4) or (Ex >= 12) then
  begin
    Result := Result + D[1];
    if Length(D) > 1 then Result := Result + '.' + Copy(D, 2, 20);
    if Ex < 0 then Result := Result + 'e-' else Result := Result + 'e+';
    Result := Result + Format('%.2d', [Abs(Ex)]);
  end
  else if Ex < 0 then
    Result := Result + '0.' + StringOfChar('0', -Ex - 1) + D
  else if Length(D) <= Ex + 1 then
    Result := Result + D + StringOfChar('0', Ex + 1 - Length(D))
  else
    Result := Result + Copy(D, 1, Ex + 1) + '.' + Copy(D, Ex + 2, 20);
end;

function Evaluate(const Text: string): string;
var
  V: Double;
begin
  S := Text;
  P := 1;
  Depth := 0;
  try
    V := Expr;
    if Peek <> #0 then raise ECalc.Create('syntax');
    if IsNan(V) or IsInfinite(V) then raise ECalc.Create('math');
    Result := Format12(V);
  except
    on E: ECalc do Result := 'Error: ' + E.Message;
  end;
end;

var
  Line, W: string;
  Len: Integer;           { bytes in the line (only MaxLen are kept) }
  Blank, Bad: Boolean;    { only spaces/tabs; has a byte that is not allowed }
  Interactive: Boolean;
  I: Integer;

procedure AddByte(C: Char);
begin
  if Len < MaxLen then Line := Line + C;
  Inc(Len);
  if not (C in [' ', #9]) then Blank := False;
  if not (C in ['0'..'9', '+', '-', '*', '/', '%', '^', '(', ')', '.', ' ', #9]) then Bad := True;
end;

{ Reads one line byte by byte (a NUL cannot hide in it); a trailing CR is dropped. }
procedure ReadLine;
var
  C, Prev: Char;
  Have: Boolean;
begin
  Line := '';
  Len := 0;
  Blank := True;
  Bad := False;
  Have := False;  { Prev: last byte, held back so that a trailing CR can be dropped }
  Prev := #0;
  while not EOF(Input) do
  begin
    Read(Input, C);
    if C = #10 then Break;
    if Have then AddByte(Prev);
    Prev := C;
    Have := True;
  end;
  if Have and (Prev <> #13) then AddByte(Prev);
end;

begin
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow, exUnderflow, exPrecision]);
  Interactive := True;
  for I := 1 to ParamCount do
    if ParamStr(I) = '--batch' then Interactive := False;
  if Interactive then
  begin
    WriteLn('Calculator (Pascal). Type an expression, q to quit.');
    Write('> ');
  end;
  while not EOF(Input) do
  begin
    ReadLine;
    W := Trim(Line);
    if Interactive and (Len <= MaxLen) and ((W = 'q') or (W = 'quit') or (W = 'exit')) then Break;
    if not Blank then
      if Bad or (Len > MaxLen) then WriteLn('Error: syntax')
      else WriteLn(Evaluate(Line));
    if Interactive then Write('> ');
  end;
end.
