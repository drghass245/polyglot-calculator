;;;; Basic calculator in Common Lisp (SBCL): REPL, or batch mode with --batch.
;;;; Floats are IEEE doubles with traps masked; the remainder and the output digits use
;;;; exact rational arithmetic.

(define-condition calc-error (error) ((msg :initarg :msg :reader msg)))
(defun fail (msg) (error 'calc-error :msg msg))

(defvar *s*)   ; expression being parsed
(defvar *p*)   ; current position
(defvar *depth* 0)                      ; nesting of ( unary-signs ^
(defconstant +max-len+ 1000)            ; longer lines are a syntax error
(defconstant +max-depth+ 100)           ; deeper nesting is a syntax error

(defun nest (step)
  (incf *depth* step)
  (when (> *depth* +max-depth+) (fail "syntax")))

(defun peek-char* ()
  (loop while (and (< *p* (length *s*)) (member (char *s* *p*) '(#\Space #\Tab)))
        do (incf *p*))
  (if (< *p* (length *s*)) (char *s* *p*) nil))

(defun digit-at (i) (and (< i (length *s*)) (digit-char-p (char *s* i))))

(defun finite-p (v)
  (and (= v v) (< (abs v) sb-ext:double-float-positive-infinity)))

(defun fmod (x y)
  ;; exact remainder with the sign of the dividend, like C fmod
  (if (not (finite-p x)) (- x x) (float (rem (rational x) (rational y)) 1d0)))

(defun parse-expr ()                    ; + -
  (let ((v (parse-term)))
    (loop for c = (peek-char*)
          while (member c '(#\+ #\-))
          do (incf *p*)
             (setf v (if (char= c #\+) (+ v (parse-term)) (- v (parse-term)))))
    v))

(defun parse-term ()                    ; * / %
  (let ((v (parse-unary)))
    (loop for c = (peek-char*)
          while (member c '(#\* #\/ #\%))
          do (incf *p*)
             (let ((r (parse-unary)))
               (setf v (cond ((char= c #\*) (* v r))
                             ((zerop r) (fail "division by zero"))
                             ((char= c #\/) (/ v r))
                             (t (fmod v r))))))
    v))

(defun parse-unary ()                   ; - +
  (case (peek-char*)
    (#\- (incf *p*) (nest 1) (prog1 (- (parse-unary)) (nest -1)))
    (#\+ (incf *p*) (nest 1) (prog1 (parse-unary) (nest -1)))
    (t (parse-power))))

(defun parse-power ()                   ; ^ (right-associative)
  (let ((base (parse-primary)))
    (if (not (eql (peek-char*) #\^))
        base
        (progn
          (incf *p*)
          (nest 1)
          (let* ((e (prog1 (parse-unary) (nest -1)))
                 (r (cond ((and (minusp base) (/= e (ffloor e))) (fail "math")) ; would be complex
                          ((zerop e) 1d0)
                          (t (expt base e)))))
            (unless (and (realp r) (finite-p r)) (fail "math"))
            (float r 1d0))))))

(defun parse-primary ()
  (let ((c (peek-char*)))
    (cond ((eql c #\()
           (incf *p*)
           (nest 1)
           (let ((v (parse-expr)))
             (unless (eql (peek-char*) #\)) (fail "syntax"))
             (incf *p*)
             (nest -1)
             v))
          ((or (digit-at *p*) (and (eql c #\.) (digit-at (1+ *p*))))
           ;; read digits [. digits] exactly as a rational, then round once to a double
           (let ((int 0) (scale 1))
             (loop while (digit-at *p*)
                   do (setf int (+ (* int 10) (digit-char-p (char *s* *p*)))) (incf *p*))
             (when (and (< *p* (length *s*)) (char= (char *s* *p*) #\.))
               (incf *p*)
               (loop while (digit-at *p*)
                     do (setf int (+ (* int 10) (digit-char-p (char *s* *p*)))
                              scale (* scale 10))
                        (incf *p*)))
             ;; 2^1024 - 2^970 and above rounds to infinity
             (when (>= (/ int scale) (- (expt 2 1024) (expt 2 970))) (fail "math"))
             (float (/ int scale) 1d0)))
          (t (fail "syntax")))))

(defun format12 (v)
  ;; same output as C printf("%.12g"): exact digits of the double, rounded half to even
  (if (zerop v)
      "0"
      (let* ((x (rational (abs v)))
             (e (floor (log (abs v) 10))))
        ;; find e with 10^11 <= round(x * 10^(11-e)) < 10^12
        (let ((n (round (* x (expt 10 (- 11 e))))))     ; ROUND on rationals rounds ties to even
          (loop while (>= n (expt 10 12)) do (incf e) (setf n (round (* x (expt 10 (- 11 e))))))
          (loop while (< n (expt 10 11)) do (decf e) (setf n (round (* x (expt 10 (- 11 e))))))
          (let* ((d (string-right-trim "0" (princ-to-string n)))
                 (sign (if (minusp v) "-" "")))
            (cond ((or (< e -4) (>= e 12))
                   (format nil "~a~a~:[.~a~;~*~]e~a~2,'0d" sign (char d 0) (= (length d) 1)
                           (subseq d 1) (if (minusp e) "-" "+") (abs e)))
                  ((minusp e)
                   (format nil "~a0.~a~a" sign (make-string (- (- e) 1) :initial-element #\0) d))
                  ((<= (length d) (1+ e))
                   (format nil "~a~a~a" sign d (make-string (- (1+ e) (length d)) :initial-element #\0)))
                  (t (format nil "~a~a.~a" sign (subseq d 0 (1+ e)) (subseq d (1+ e))))))))))

(defun drop-cr (line)
  "LINE without one trailing carriage return (Windows line ending)."
  (let ((n (length line)))
    (if (and (plusp n) (char= (char line (1- n)) #\Return)) (subseq line 0 (1- n)) line)))

(defun evaluate (text)
  (let ((*s* text) (*p* 0) (*depth* 0))
    (handler-case
        (sb-int:with-float-traps-masked (:overflow :invalid :divide-by-zero :inexact :underflow)
          (when (or (> (length text) +max-len+)
                    (notevery (lambda (c) (or (char<= #\0 c #\9) (find c "+-*/%^().") (char= c #\Space) (char= c #\Tab))) text))
            (fail "syntax"))
          (let ((v (parse-expr)))
            (when (peek-char*) (fail "syntax"))
            (unless (finite-p v) (fail "math"))
            (format12 v)))
      (calc-error (c) (format nil "Error: ~a" (msg c))))))

(defun main ()
  (let ((in nil)
        (interactive (and (interactive-stream-p *standard-input*)
                          (not (member "--batch" sb-ext:*posix-argv* :test #'string=)))))
    ;; stdin again as bytes (Latin-1), on the descriptor or handle SBCL already uses for *stdin*
    ;; (a plain 0 is not a valid handle on Windows)
    (setf in (sb-sys:make-fd-stream (sb-sys:fd-stream-fd sb-sys:*stdin*)
                                    :input t :buffering :full :external-format :latin-1))
    (when interactive (format t "Calculator (Lisp). Type an expression, q to quit.~%> ") (finish-output))
    (loop for line = (read-line in nil)
          while line
          do (let ((w (string-trim '(#\Space #\Tab) (drop-cr line))))
               (when (and interactive (member w '("q" "quit" "exit") :test #'string=)) (return))
               (when (plusp (length w)) (write-line (evaluate (drop-cr line))))
               (when interactive (format t "> "))
               (finish-output)))))

(main)
