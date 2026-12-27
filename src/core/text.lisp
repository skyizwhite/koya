(defpackage #:koya-core/text
  (:use #:cl)
  (:export #:text
           #:render))
(in-package #:koya-core/text)

(defstruct (text (:constructor make-text (words values)))
  words values)

(defun text (words &rest values)
  (make-text words values))

(defun render (text &optional (word #'identity))
  (typecase text
    (text (apply #'format nil (funcall word (text-words text))
                 (mapcar (lambda (value) (render value word)) (text-values text))))
    (cons (mapcar (lambda (value) (render value word)) text))
    (t text)))
