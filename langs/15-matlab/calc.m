% Basic calculator (MATLAB language, runs on GNU Octave): REPL, or batch mode with --batch.
1; % marks this file as a script, not a function file

function v = expr_() % + -
  v = term_();
  while any(strcmp(peek_(), {'+', '-'}))
    if strcmp(take_(), '+'), v = v + term_(); else, v = v - term_(); end
  end
end

function v = term_() % * / %
  v = unary_();
  while any(strcmp(peek_(), {'*', '/', '%'}))
    op = take_();
    r = unary_();
    if strcmp(op, '*'), v = v * r;
    elseif r == 0, error('calc:e', 'division by zero');
    elseif strcmp(op, '/'), v = v / r;
    else, v = fmod_(v, r);
    end
  end
end

% Exact remainder with the sign of the dividend, like C fmod (rem() computes x - y.*fix(x./y)
% and loses precision). Subtracts y*2^k for k = n..0; every subtraction is exact.
function r = fmod_(x, y)
  a = abs(x); b = abs(y);
  if ~isfinite(a) || isnan(b), r = NaN; return; end
  if a < b, r = x; return; end
  k = 0;
  while b * 2^(k + 1) <= a, k = k + 1; end
  for i = k:-1:0
    if a >= b * 2^i, a = a - b * 2^i; end
  end
  if x < 0, r = -a; else, r = a; end
end

function v = unary_() % - +
  if any(strcmp(peek_(), {'-', '+'}))
    sgn = take_();
    nest_(1);
    v = unary_();
    nest_(-1);
    if sgn == '-', v = -v; end
  else, v = power_();
  end
end

function v = power_() % ^ (right-associative)
  v = primary_();
  if strcmp(peek_(), '^')
    take_();
    nest_(1);
    e = unary_();
    nest_(-1);
    v = v ^ e;
    if ~isreal(v) || ~isfinite(v), error('calc:e', 'math'); end
  end
end

function v = primary_()
  t = take_();
  if strcmp(t, '(')
    nest_(1);
    v = expr_();
    if ~strcmp(take_(), ')'), error('calc:e', 'syntax'); end
    nest_(-1);
  elseif ~isempty(regexp(t, '^([0-9]+\.?[0-9]*|\.[0-9]+)$', 'once'))
    v = sscanf(t, '%f'); % str2double returns Inf for tiny numbers
    if isinf(v), error('calc:e', 'math'); end % too big for a double
  else
    error('calc:e', 'syntax');
  end
end

function nest_(step)
  global DEPTH
  DEPTH = DEPTH + step;
  if DEPTH > 100, error('calc:e', 'syntax'); end % deeper nesting is a syntax error
end

function t = peek_()
  global TOKENS POS
  if POS <= numel(TOKENS), t = TOKENS{POS}; else, t = ''; end
end

function t = take_()
  global POS
  t = peek_();
  POS = POS + 1;
end

% Same output as C printf("%.12g"). Done by hand because sprintf rounds exact ties up on
% Windows: take 26 exact digits and round to 12, ties to even.
function s = format_(v)
  if v == 0, s = '0'; return; end
  t = sprintf('%.25e', abs(v));
  k = find(t == 'e', 1);
  dg = strrep(t(1:k - 1), '.', '');
  ex = str2double(t(k + 1:end));
  head = str2double(dg(1:12));
  rest = str2double(dg(13:26));
  if rest > 5e13 || (rest == 5e13 && mod(head, 2) == 1), head = head + 1; end
  if head >= 1e12, head = head / 10; ex = ex + 1; end
  d = regexprep(sprintf('%.0f', head), '0+$', '');
  if v < 0, sgn = '-'; else, sgn = ''; end
  if ex < -4 || ex >= 12
    if numel(d) > 1, m = [d(1) '.' d(2:end)]; else, m = d; end
    if ex < 0, es = '-'; else, es = '+'; end
    s = sprintf('%s%se%s%02d', sgn, m, es, abs(ex));
  elseif ex < 0
    s = [sgn '0.' repmat('0', 1, -ex - 1) d];
  elseif numel(d) <= ex + 1
    s = [sgn d repmat('0', 1, ex + 1 - numel(d))];
  else
    s = [sgn d(1:ex + 1) '.' d(ex + 2:end)];
  end
end

function s = evaluate(text)
  global TOKENS POS DEPTH
  % Only ASCII digits, + - * / % ^ ( ) . space and tab are allowed; at most 1000 bytes.
  if numel(text) > 1000 || ~all(ismember(text, ['0':'9' '+-*/%^(). ' "\t"]))
    s = 'Error: syntax';
    return;
  end
  TOKENS = regexp(text, '[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]', 'match');
  POS = 1;
  DEPTH = 0;
  try
    v = expr_();
    if POS <= numel(TOKENS), error('calc:e', 'syntax'); end
    if ~isfinite(v), error('calc:e', 'math'); end
    s = format_(v);
  catch err
    if ~strcmp(err.identifier, 'calc:e'), rethrow(err); end
    s = ['Error: ' err.message];
  end
end

max_recursion_depth(5000); % nesting depth 100 needs about 5 calls per level
interactive = ~any(strcmp(argv(), '--batch'));
if interactive, printf('Calculator (MATLAB/Octave). Type an expression, q to quit.\n'); end
while true
  if interactive
    try
      line = input('> ', 's'); % fgetl(stdin) lags one line behind on a terminal
    catch
      break; % end of input
    end
  else
    line = fgetl(stdin);
    if ~ischar(line), break; end
    if ~isempty(line) && line(end) == "\r", line(end) = []; end
  end
  if interactive && any(strcmp(strtrim(line), {'q', 'quit', 'exit'})), break; end
  if ~all(line == ' ' | line == "\t"), printf('%s\n', evaluate(line)); end
  fflush(stdout);
end
