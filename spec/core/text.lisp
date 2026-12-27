(defpackage #:koya-spec/core/text
  (:use #:cl #:rove)
  (:import-from #:koya-core/text #:text #:render))
(in-package #:koya-spec/core/text)

(deftest a-text-keeps-its-words-apart-from-its-values
  (let ((text (text "~a has ~a: ~{~a~^, ~}" "blog" (text "~a row~:p" 2) (list (text "one") "two"))))
    (ok (equal (render text) "blog has 2 rows: one, two") "it reads as it was written, texts among its values included")
    (ok (equal (render text (lambda (words) (string-upcase words))) "blog HAS 2 ROWs: ONE, two")
        "other words can be put in place of its own, and the values stay"))
  (ok (equal (render "100~ of blog" #'string-upcase) "100~ of blog") "a string is a value"))
