--  Basic calculator: REPL, or batch mode with --batch / piped stdin.
with Ada.Text_IO;                       use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Numerics;
with Ada.Strings;
with Ada.Strings.Fixed;                 use Ada.Strings.Fixed;
with Ada.Strings.Maps;
with Ada.Long_Float_Text_IO;
with Ada.Numerics.Long_Elementary_Functions;

procedure Calc is

   Calc_Error : exception;

   Max_Len   : constant := 1000;  --  longer lines are a syntax error
   Max_Depth : constant := 100;   --  deeper nesting of ( unary-signs ^ is a syntax error

   S     : String (1 .. Max_Len);  --  expression being parsed
   Len   : Natural := 0;
   P     : Positive := 1;          --  current position in S
   Depth : Natural := 0;           --  open ( + unary signs + ^ operators being read

   procedure Nest (Step : Integer) is
   begin
      Depth := Depth + Step;
      if Depth > Max_Depth then
         raise Calc_Error with "syntax";
      end if;
   end Nest;

   --  'Valid is False for infinities and NaN (a plain V = V could be folded to True).
   function Is_Finite (V : Long_Float) return Boolean is (V'Valid);

   Zero : Long_Float := 0.0;  --  a variable, so 0/0 below is not a compile-time error

   function Peek return Character is
   begin
      while P <= Len and then (S (P) = ' ' or else S (P) = ASCII.HT or else S (P) = ASCII.CR) loop
         P := P + 1;
      end loop;
      return (if P <= Len then S (P) else ASCII.NUL);
   end Peek;

   function Is_Digit (I : Positive) return Boolean is
     (I <= Len and then S (I) in '0' .. '9');

   procedure Fail (Msg : String) is
   begin
      raise Calc_Error with Msg;
   end Fail;

   --  Exact remainder with the sign of the dividend, like C fmod: subtracts y*2^k for k = n..0.
   function Fmod (X, Y : Long_Float) return Long_Float is
      A : Long_Float := abs X;
      B : constant Long_Float := abs Y;
      K : Integer := 0;
   begin
      if not Is_Finite (A) then
         return Zero / Zero;
      end if;
      if A < B then
         return X;
      end if;
      while B * 2.0 ** (K + 1) <= A loop
         K := K + 1;
      end loop;
      for I in reverse 0 .. K loop
         if A >= B * 2.0 ** I then
            A := A - B * 2.0 ** I;
         end if;
      end loop;
      return (if X < 0.0 then -A else A);
   end Fmod;

   function Expr return Long_Float;
   function Unary return Long_Float;

   function Primary return Long_Float is
      Start : Positive;
      V     : Long_Float;
      Last  : Positive;
   begin
      if Peek = '(' then
         P := P + 1;
         Nest (1);
         V := Expr;
         if Peek /= ')' then
            Fail ("syntax");
         end if;
         P := P + 1;
         Nest (-1);
         return V;
      elsif Is_Digit (P) or else (Peek = '.' and then Is_Digit (P + 1)) then
         Start := P;
         while Is_Digit (P) loop
            P := P + 1;
         end loop;
         if P <= Len and then S (P) = '.' then
            P := P + 1;
         end if;
         while Is_Digit (P) loop
            P := P + 1;
         end loop;
         --  Ada wants digits on both sides of the point: "5." -> "05.0", ".5" -> "0.5", "7" -> "07.0"
         declare
            Raw : constant String := S (Start .. P - 1);
            Num : constant String := "0" & Raw
              & (if Raw (Raw'Last) = '.' then "0" elsif Index (Raw, ".") = 0 then ".0" else "");
         begin
            Ada.Long_Float_Text_IO.Get (Num, V, Last);
         exception
            when Constraint_Error | Ada.Text_IO.Data_Error =>
               Fail ("math");  --  too big for a double
         end;
         if not Is_Finite (V) then
            Fail ("math");
         end if;
         return V;
      else
         Fail ("syntax");
         return 0.0;
      end if;
   end Primary;

   function Power return Long_Float is  --  ^ (right-associative)
      use Ada.Numerics.Long_Elementary_Functions;
      B, E, R : Long_Float;
   begin
      B := Primary;
      if Peek /= '^' then
         return B;
      end if;
      P := P + 1;
      Nest (1);
      E := Unary;
      Nest (-1);
      if E = 0.0 then
         return 1.0;
      elsif B = 0.0 then
         if E < 0.0 then
            Fail ("math");
         end if;
         return 0.0;
      elsif B < 0.0 then
         if E /= Long_Float'Truncation (E) then
            Fail ("math");
         end if;
         R := (-B) ** E;
         if Long_Float'Remainder (E, 2.0) /= 0.0 then
            R := -R;
         end if;
      else
         R := B ** E;
      end if;
      if not Is_Finite (R) then
         Fail ("math");
      end if;
      return R;
   exception
      when Constraint_Error | Ada.Numerics.Argument_Error =>
         Fail ("math");
         return 0.0;
   end Power;

   function Unary return Long_Float is  --  - +
      V : Long_Float;
      C : constant Character := Peek;
   begin
      if C = '-' or else C = '+' then
         P := P + 1;
         Nest (1);
         V := Unary;
         Nest (-1);
         return (if C = '-' then -V else V);
      end if;
      return Power;
   end Unary;

   function Term return Long_Float is  --  * / %
      V, R : Long_Float;
      C    : Character;
   begin
      V := Unary;
      while Peek = '*' or else Peek = '/' or else Peek = '%' loop
         C := Peek;
         P := P + 1;
         R := Unary;
         if C = '*' then
            V := V * R;
         elsif R = 0.0 then
            Fail ("division by zero");
         elsif C = '/' then
            V := V / R;
         else
            V := Fmod (V, R);
         end if;
      end loop;
      return V;
   end Term;

   function Expr return Long_Float is  --  + -
      V : Long_Float;
      C : Character;
   begin
      V := Term;
      while Peek = '+' or else Peek = '-' loop
         C := Peek;
         P := P + 1;
         if C = '+' then
            V := V + Term;
         else
            V := V - Term;
         end if;
      end loop;
      return V;
   end Expr;

   --  Same output as C printf("%.12g"): take 26 digits, round to 12, ties to even.
   function Format12 (V : Long_Float) return String is
      Buf  : String (1 .. 40);
      Ex   : Integer;
      Head : Long_Long_Integer;
   begin
      if V = 0.0 then
         return "0";
      end if;
      Ada.Long_Float_Text_IO.Put (Buf, abs V, Aft => 25, Exp => 4);  --  d.ddd...E+XXX
      declare
         T    : constant String := Trim (Buf, Ada.Strings.Both);
         K    : constant Natural := Index (T, "E");
         Dg   : constant String := T (T'First) & T (T'First + 2 .. K - 1);
         Rest : constant String := Dg (Dg'First + 12 .. Dg'First + 25);
         Half : constant String := "50000000000000";
      begin
         Ex := Integer'Value (T (K + 1 .. T'Last));
         Head := Long_Long_Integer'Value (Dg (Dg'First .. Dg'First + 11));
         if Rest > Half or else (Rest = Half and then Head mod 2 = 1) then
            Head := Head + 1;
         end if;
         if Head >= 1_000_000_000_000 then
            Head := Head / 10;
            Ex := Ex + 1;
         end if;
         declare
            D0   : constant String := Trim (Long_Long_Integer'Image (Head), Ada.Strings.Both);
            Last : Natural := D0'Last;
            Sign : constant String := (if V < 0.0 then "-" else "");
         begin
            while Last > D0'First and then D0 (Last) = '0' loop
               Last := Last - 1;
            end loop;
            declare
               D  : constant String (1 .. Last - D0'First + 1) := D0 (D0'First .. Last);
               AE : constant String := Trim (Integer'Image (abs Ex), Ada.Strings.Both);
            begin
               if Ex < -4 or else Ex >= 12 then
                  return Sign & D (1) & (if D'Length > 1 then "." & D (2 .. D'Last) else "")
                    & "e" & (if Ex < 0 then "-" else "+") & (if abs Ex < 10 then "0" else "") & AE;
               elsif Ex < 0 then
                  return Sign & "0." & ((-Ex - 1) * '0') & D;
               elsif D'Length <= Ex + 1 then
                  return Sign & D & ((Ex + 1 - D'Length) * '0');
               else
                  return Sign & D (1 .. Ex + 1) & "." & D (Ex + 2 .. D'Last);
               end if;
            end;
         end;
      end;
   end Format12;

   use type Ada.Strings.Maps.Character_Set;

   --  Every byte except the allowed operator characters, space and tab (digits are tested apart).
   Not_Allowed : constant Ada.Strings.Maps.Character_Set :=
     not Ada.Strings.Maps.To_Set ("+-*/%^(). " & ASCII.HT);

   function Evaluate (Text : String) return String is
      V : Long_Float;
   begin
      Len := Text'Length;
      if Len > Max_Len then
         Fail ("syntax");
      end if;
      for C of Text loop
         if C not in '0' .. '9' and then Ada.Strings.Maps.Is_In (C, Not_Allowed) then
            Fail ("syntax");
         end if;
      end loop;
      S (1 .. Len) := Text;
      P := 1;
      Depth := 0;
      V := Expr;
      if Peek /= ASCII.NUL then
         Fail ("syntax");
      end if;
      if not Is_Finite (V) then
         Fail ("math");
      end if;
      return Format12 (V);
   exception
      when E : Calc_Error =>
         return "Error: " & Ada.Exceptions.Exception_Message (E);
   end Evaluate;

   Interactive : Boolean := True;
begin
   for I in 1 .. Ada.Command_Line.Argument_Count loop
      if Ada.Command_Line.Argument (I) = "--batch" then
         Interactive := False;
      end if;
   end loop;
   if Interactive then
      Put_Line ("Calculator (Ada). Type an expression, q to quit.");
      Put ("> ");
   end if;
   while not End_Of_File loop
      declare
         --  Read the line in chunks, so any length works; only the first Max_Len + 2 bytes are kept.
         Chunk : String (1 .. 512);
         Kept  : String (1 .. Max_Len + 2);
         N     : Natural := 0;
         L     : Natural;
         Blank : Boolean := True;
         Spaces : constant Ada.Strings.Maps.Character_Set :=
           Ada.Strings.Maps.To_Set (" " & ASCII.HT);
      begin
         loop
            begin
               Get_Line (Chunk, L);
            exception
               when End_Error => L := 0;  --  input ended right after a full chunk
            end;
            declare
               Last : Natural := L;
            begin
               if L < Chunk'Last and then L > 0 and then Chunk (L) = ASCII.CR then
                  Last := L - 1;  --  the line ends in this chunk: drop one trailing CR
               end if;
               if Last > 0 and then Index (Chunk (1 .. Last), Spaces, Ada.Strings.Outside) /= 0 then
                  Blank := False;
               end if;
               if N < Kept'Last and then Last > 0 then
                  declare
                     Take : constant Natural := Natural'Min (Last, Kept'Last - N);
                  begin
                     Kept (N + 1 .. N + Take) := Chunk (1 .. Take);
                     N := N + Take;
                  end;
               end if;
            end;
            exit when L < Chunk'Last;
         end loop;
         exit when Interactive and then (Trim (Kept (1 .. N), Ada.Strings.Both) in "q" | "quit" | "exit");
         if not Blank then
            Put_Line (Evaluate (Kept (1 .. N)));
         end if;
         if Interactive then
            Put ("> ");
         end if;
      end;
   end loop;
end Calc;
