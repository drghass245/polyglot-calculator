# Basic calculator: REPL, or batch mode with --batch / piped stdin.

# Exact remainder with the sign of the dividend, like C fmod (R's %% follows the divisor and
# x - y*trunc(x/y) loses precision). Subtracts y*2^k for k = n..0; every subtraction is exact.
fmod <- function(x, y) {
  a <- abs(x); b <- abs(y)
  if (!is.finite(a) || is.nan(b)) return(NaN)
  if (a < b) return(x)
  k <- 0
  while (b * 2^(k + 1) <= a) k <- k + 1
  for (i in k:0) if (a >= b * 2^i) a <- a - b * 2^i
  if (x < 0) -a else a
}

# Same output as C printf("%.12g"). Done by hand because sprintf on Windows rounds exact ties
# up: take many digits and round to 12, ties to even. sprintf on Windows is exact only to about
# 17 digits (a value extremely close to a tie may then round the wrong way); on Linux it is exact.
format12 <- function(v) {
  if (v == 0) return("0")
  n <- if (.Platform$OS.type == "windows") 17 else 26
  parts <- strsplit(sprintf("%.*e", n - 1, abs(v)), "e", fixed = TRUE)[[1]]
  dg <- gsub(".", "", parts[1], fixed = TRUE)
  ex <- as.integer(parts[2])
  head <- as.numeric(substr(dg, 1, 12))
  rest <- substr(dg, 13, n)
  half <- paste0("5", strrep("0", n - 13))
  if (rest > half || (rest == half && head %% 2 == 1)) head <- head + 1
  if (head >= 1e12) { head <- head / 10; ex <- ex + 1 }
  d <- sub("0+$", "", sprintf("%.0f", head))
  sign <- if (v < 0) "-" else ""
  if (ex < -4 || ex >= 12) {
    mant <- if (nchar(d) > 1) paste0(substr(d, 1, 1), ".", substr(d, 2, nchar(d))) else d
    return(paste0(sign, mant, "e", if (ex < 0) "-" else "+", sprintf("%02d", abs(ex))))
  }
  if (ex < 0) return(paste0(sign, "0.", strrep("0", -ex - 1), d))
  if (nchar(d) <= ex + 1) return(paste0(sign, d, strrep("0", ex + 1 - nchar(d))))
  paste0(sign, substr(d, 1, ex + 1), ".", substr(d, ex + 2, nchar(d)))
}

MAX_LEN <- 1000   # longer lines are a syntax error
MAX_DEPTH <- 100  # deeper nesting of ( unary-signs ^ is a syntax error

# One line as raw bytes (the newline and one trailing \r dropped), or NULL at end of input.
# Bytes past MAX_LEN + 1 are counted but not kept.
read_line <- function(con) {
  buf <- raw(MAX_LEN + 1)
  n <- 0
  repeat {
    b <- readBin(con, "raw", 1)
    if (length(b) == 0) { if (n == 0) return(NULL) else break }
    if (b == as.raw(10)) break
    n <- n + 1
    if (n <= MAX_LEN + 1) buf[n] <- b
  }
  if (n <= MAX_LEN + 1 && n > 0 && buf[n] == as.raw(13)) n <- n - 1
  list(bytes = buf[seq_len(min(n, MAX_LEN + 1))], len = n)
}

# ALLOWED bytes: 0-9 + - * / % ^ ( ) . space tab
allowed <- as.raw(c(48:57, 43, 45, 42, 47, 37, 94, 40, 41, 46, 32, 9))

evaluate <- function(line) {
  if (line$len > MAX_LEN || !all(line$bytes %in% allowed)) return("Error: syntax")
  text <- rawToChar(line$bytes)
  depth <- 0
  nest <- function(step) {
    depth <<- depth + step
    if (depth > MAX_DEPTH) fail("syntax")
  }
  tokens <- regmatches(text, gregexpr("[0-9]+\\.?[0-9]*|\\.[0-9]+|[^ \t]", text, perl = TRUE))[[1]]
  pos <- 1
  peek <- function() if (pos <= length(tokens)) tokens[pos] else ""
  take <- function() { t <- peek(); pos <<- pos + 1; t }
  fail <- function(msg) stop(structure(class = c("calc_error", "error", "condition"),
                                       list(message = msg, call = NULL)))

  expr <- function() { # + -
    v <- term()
    while (peek() %in% c("+", "-")) v <- if (take() == "+") v + term() else v - term()
    v
  }
  term <- function() { # * / %
    v <- unary()
    while (peek() %in% c("*", "/", "%")) {
      op <- take()
      r <- unary()
      if (op == "*") v <- v * r
      else if (!is.nan(r) && r == 0) fail("division by zero")
      else if (op == "/") v <- v / r
      else v <- fmod(v, r)
    }
    v
  }
  unary <- function() { # - +
    if (peek() == "-" || peek() == "+") {
      sign <- take()
      nest(1)
      v <- unary()
      nest(-1)
      return(if (sign == "-") -v else v)
    }
    power()
  }
  power <- function() { # ^ (right-associative)
    base <- primary()
    if (peek() != "^") return(base)
    take()
    nest(1)
    e <- unary()
    nest(-1)
    r <- base ^ e
    if (!is.finite(r)) fail("math")
    r
  }
  primary <- function() {
    t <- take()
    if (t == "(") {
      nest(1)
      v <- expr()
      if (take() != ")") fail("syntax")
      nest(-1)
      return(v)
    }
    if (grepl("^([0-9]+\\.?[0-9]*|\\.[0-9]+)$", t, perl = TRUE)) {
      v <- as.numeric(t)
      if (is.infinite(v)) fail("math") # too big for a double
      return(v)
    }
    fail("syntax")
  }

  tryCatch({
    v <- expr()
    if (pos <= length(tokens)) fail("syntax")
    if (!is.finite(v)) fail("math")
    format12(v)
  }, calc_error = function(e) paste0("Error: ", conditionMessage(e)))
}

con <- file("stdin", "rb")
interactive_mode <- isatty(stdin()) && !("--batch" %in% commandArgs(trailingOnly = TRUE))
if (interactive_mode) cat("Calculator (R). Type an expression, q to quit.\n> ")
repeat {
  line <- read_line(con)
  if (is.null(line)) break
  if (interactive_mode && trimws(rawToChar(line$bytes[line$bytes != as.raw(0)])) %in% c("q", "quit", "exit")) break
  if (line$len > MAX_LEN || !all(line$bytes %in% as.raw(c(32, 9)))) cat(evaluate(line), "\n", sep = "")
  if (interactive_mode) cat("> ")
  flush(stdout())
}
