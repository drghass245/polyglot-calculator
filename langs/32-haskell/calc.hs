-- Basic calculator: REPL, or batch mode with --batch / piped stdin.
-- The parser works on a token list and returns Either an error or (value, rest).
-- The remainder and the output digits use exact Rational arithmetic.
module Main (main) where

import Control.Monad (unless, when)
import Data.Char (isDigit, isSpace)
import Data.List (dropWhileEnd)
import Data.Ratio (denominator, numerator)
import System.Environment (getArgs)
import System.IO

type Result a = Either String a

tokenize :: String -> [String]
tokenize [] = []
tokenize s@(c : cs)
  | isSpace c = tokenize cs
  | isDigit c = let (n, rest) = number s in n : tokenize rest
  | c == '.', (d : _) <- cs, isDigit d = let (n, rest) = number s in n : tokenize rest
  | otherwise = [c] : tokenize cs
  where
    number str =
      let (a, r1) = span isDigit str
       in case r1 of
            ('.' : r2) -> let (b, r3) = span isDigit r2 in (a ++ "." ++ b, r3)
            _ -> (a, r1)

maxLen, maxDepth :: Int
maxLen = 1000 -- longer lines are a syntax error
maxDepth = 100 -- deeper nesting of ( unary-signs ^ is a syntax error

-- the first Int argument of the parser functions is the current nesting depth
nest :: Int -> (Int -> Result a) -> Result a
nest d k = if d + 1 > maxDepth then Left "syntax" else k (d + 1)

expr, term, unary, power, primary :: Int -> [String] -> Result (Double, [String])
expr d ts = term d ts >>= go
  where -- + -
    go (v, "+" : rest) = term d rest >>= \(r, rest') -> go (v + r, rest')
    go (v, "-" : rest) = term d rest >>= \(r, rest') -> go (v - r, rest')
    go done = Right done

term d ts = unary d ts >>= go
  where -- * / %
    go (v, op : rest)
      | op `elem` ["*", "/", "%"] = do
          (r, rest') <- unary d rest
          x <- apply op v r
          go (x, rest')
    go done = Right done
    apply "*" v r = Right (v * r)
    apply _ _ 0 = Left "division by zero"
    apply "/" v r = Right (v / r)
    apply _ v r = Right (fmod v r)

unary d ("-" : rest) = nest d $ \d' -> fmap (\(v, r) -> (negate v, r)) (unary d' rest)
unary d ("+" : rest) = nest d $ \d' -> unary d' rest
unary d ts = power d ts

power d ts = do -- ^ (right-associative)
  (b, rest) <- primary d ts
  case rest of
    "^" : rest' -> do
      (e, rest'') <- nest d $ \d' -> unary d' rest'
      let r = b ** e
      if isNaN r || isInfinite r then Left "math" else Right (r, rest'')
    _ -> Right (b, rest)

primary d ("(" : rest) = do
  (v, rest') <- nest d $ \d' -> expr d' rest
  case rest' of
    ")" : rest'' -> Right (v, rest'')
    _ -> Left "syntax"
primary _ (t : rest)
  | all (\c -> isDigit c || c == '.') t && any isDigit t =
      let v = fromRational (readNumber t) :: Double -- exact, so overflow is detected as Infinity
       in if isInfinite v then Left "math" else Right (v, rest)
primary _ _ = Left "syntax"

-- digits [. digits] as an exact Rational
readNumber :: String -> Rational
readNumber t =
  let (a, b) = break (== '.') t
      frac = drop 1 b
   in fromInteger (read ('0' : a ++ frac)) / 10 ^ length frac

-- exact remainder with the sign of the dividend, like C fmod
fmod :: Double -> Double -> Double
fmod x y
  | isNaN x || isInfinite x = 0 / 0
  | otherwise =
      let rx = toRational x
          ry = toRational y
          q = truncate (rx / ry) :: Integer
       in fromRational (rx - fromInteger q * ry)

-- same output as C printf("%.12g"): exact digits, rounded half to even
format12 :: Double -> String
format12 v
  | v == 0 = "0"
  | otherwise =
      let x = abs (toRational v)
          scaled e = round (x * 10 ^^ (11 - e)) :: Integer -- round on Rational: ties to even
          fix e
            | scaled e >= 10 ^ (12 :: Int) = fix (e + 1)
            | scaled e < 10 ^ (11 :: Int) = fix (e - 1)
            | otherwise = e
          e0 = fix (floor (logBase 10 (abs v)) :: Integer)
          d = dropWhileEnd (== '0') (show (scaled e0))
          sign = if v < 0 then "-" else ""
          ei = fromInteger e0 :: Int
          two n = if n < 10 then '0' : show n else show n
       in sign ++ case () of
            _
              | ei < -4 || ei >= 12 ->
                  take 1 d ++ (if length d > 1 then '.' : drop 1 d else "")
                    ++ "e" ++ (if ei < 0 then "-" else "+") ++ two (abs ei)
              | ei < 0 -> "0." ++ replicate (-ei - 1) '0' ++ d
              | length d <= ei + 1 -> d ++ replicate (ei + 1 - length d) '0'
              | otherwise -> take (ei + 1) d ++ "." ++ drop (ei + 1) d

evaluate :: String -> String
evaluate text
  | length text > maxLen || not (all allowed text) = "Error: syntax"
  | otherwise = case expr 0 (tokenize text) of
      Left e -> "Error: " ++ e
      Right (_, _ : _) -> "Error: syntax"
      Right (v, [])
        | isNaN v || isInfinite v -> "Error: math"
        | otherwise -> format12 v
  where
    allowed c = (c >= '0' && c <= '9') || c `elem` "+-*/%^(). \t"

main :: IO ()
main = do
  args <- getArgs
  tty <- hIsTerminalDevice stdin
  let interactive = tty && "--batch" `notElem` args
  hSetBuffering stdout NoBuffering
  hSetEncoding stdin latin1 -- bytes, so invalid UTF-8 cannot raise a decoding error
  hSetNewlineMode stdin noNewlineTranslation
  when interactive $ putStr "Calculator (Haskell). Type an expression, q to quit.\n> "
  let loop = do
        eof <- isEOF
        unless eof $ do
          raw <- getLine
          let line = if not (null raw) && last raw == '\r' then init raw else raw
          let w = dropWhileEnd isSpace (dropWhile isSpace line)
          unless (interactive && w `elem` ["q", "quit", "exit"]) $ do
            unless (all (`elem` " \t") line) $ putStrLn (evaluate line)
            when interactive $ putStr "> "
            loop
  loop
