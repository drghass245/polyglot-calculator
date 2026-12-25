;; Basic calculator: REPL, or batch mode with --batch / piped stdin.
(ns calc
  (:require [clojure.string :as str])
  (:import (java.io BufferedReader InputStreamReader)
           (java.math BigDecimal MathContext RoundingMode)))

(defn fail [msg] (throw (ex-info msg {:calc true})))

(def max-len 1000)   ; longer lines are a syntax error
(def max-depth 100)  ; deeper nesting of ( unary-signs ^ is a syntax error
(def ^:dynamic *depth* 0)

(defmacro nested "Runs body one nesting level deeper." [& body]
  `(binding [*depth* (inc *depth*)]
     (when (> *depth* max-depth) (fail "syntax"))
     ~@body))

(defn tokenize [text] (vec (re-seq #"[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]" text)))

;; Every parser function takes [tokens pos] and returns [value next-pos].
(declare expr)

(defn primary [ts p]
  (let [t (get ts p "")]
    (cond
      (= t "(") (let [[v p2] (nested (expr ts (inc p)))]
                  (if (= (get ts p2) ")") [v (inc p2)] (fail "syntax")))
      (re-matches #"[0-9]+\.?[0-9]*|\.[0-9]+" t)
      (let [v (Double/parseDouble t)]
        (if (Double/isInfinite v) (fail "math") [v (inc p)])) ; too big for a double
      :else (fail "syntax"))))

;; exact remainder with the sign of the dividend, like C fmod (Clojure's rem on doubles is not exact)
(defn fmod [x y]
  (if (or (Double/isNaN x) (Double/isInfinite x))
    Double/NaN
    (.doubleValue (.remainder (BigDecimal. (double x)) (BigDecimal. (double y))))))

(declare unary)

(defn power [ts p] ; ^ (right-associative)
  (let [[b p2] (primary ts p)]
    (if (= (get ts p2) "^")
      (let [[e p3] (nested (unary ts (inc p2)))
            r (Math/pow b e)]
        (if (or (Double/isNaN r) (Double/isInfinite r)) (fail "math") [r p3]))
      [b p2])))

(defn unary [ts p] ; - +
  (case (get ts p)
    "-" (let [[v p2] (nested (unary ts (inc p)))] [(- v) p2])
    "+" (nested (unary ts (inc p)))
    (power ts p)))

(defn term [ts p] ; * / %
  (loop [[v p] (unary ts p)]
    (let [op (get ts p)]
      (if (#{"*" "/" "%"} op)
        (let [[r p2] (unary ts (inc p))]
          (recur [(cond (= op "*") (* v r)
                        (zero? r) (fail "division by zero")
                        (= op "/") (/ v r)
                        :else (fmod v r))
                  p2]))
        [v p]))))

(defn expr [ts p] ; + -
  (loop [[v p] (term ts p)]
    (case (get ts p)
      "+" (let [[r p2] (term ts (inc p))] (recur [(+ v r) p2]))
      "-" (let [[r p2] (term ts (inc p))] (recur [(- v r) p2]))
      [v p])))

;; same output as C printf("%.12g"): exact decimal value rounded half to even
(defn format12 [v]
  (if (zero? v)
    "0"
    (let [d (.stripTrailingZeros (.round (BigDecimal. (double v)) (MathContext. 12 RoundingMode/HALF_EVEN)))
          e (- (.precision d) (.scale d) 1)]
      (if (<= -4 e 11)
        (.toPlainString d)
        (let [digits (str (.abs (.unscaledValue d)))]
          (str (when (neg? v) "-") (first digits)
               (when (> (count digits) 1) (str "." (subs digits 1)))
               "e" (if (neg? e) "-" "+") (when (< (abs e) 10) "0") (abs e)))))))

(defn evaluate [line]
  (try
    (when (or (> (count line) max-len) (not (re-matches #"[0-9+\-*/%^(). \t]*" line)))
      (fail "syntax"))
    (let [ts (tokenize line)
          [v p] (expr ts 0)]
      (cond (< p (count ts)) (fail "syntax")
            (or (Double/isNaN v) (Double/isInfinite v)) (fail "math")
            :else (format12 v)))
    (catch clojure.lang.ExceptionInfo e
      (if (:calc (ex-data e)) (str "Error: " (ex-message e)) (throw e)))))

;; Latin-1: one char per byte, so invalid UTF-8 cannot throw. Lines end at \n only; one trailing \r is dropped.
(def input (BufferedReader. (InputStreamReader. System/in "ISO-8859-1")))

(defn read-line-bytes []
  (let [sb (StringBuilder.)]
    (loop [c (.read input)]
      (cond (and (neg? c) (zero? (.length sb))) nil
            (or (neg? c) (= c 10))
            (do (when (and (pos? (.length sb)) (= (.charAt sb (dec (.length sb))) \return))
                  (.setLength sb (dec (.length sb))))
                (str sb))
            :else (do (.append sb (char c)) (recur (.read input)))))))

(let [console (System/console)
      interactive (and console (.isTerminal console) (not (some #{"--batch"} *command-line-args*)))]
  (when interactive (print "Calculator (Clojure). Type an expression, q to quit.\n> ") (flush))
  (loop []
    (when-let [line (read-line-bytes)]
      (let [w (str/replace line #"^[ \t]+|[ \t]+$" "")]
        (when-not (and interactive (#{"q" "quit" "exit"} w))
          (when (seq w) (println (evaluate line)))
          (when interactive (print "> "))
          (flush)
          (recur))))))
