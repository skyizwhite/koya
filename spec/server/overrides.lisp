(defpackage #:koya-spec/server/overrides
  (:use #:cl)
  (:import-from #:sb-posix #:unsetenv)
  (:export #:setting #:override #:restore-overrides))
(in-package #:koya-spec/server/overrides)

(defvar *saved* '())

(defgeneric setting (name)
  (:method ((name string)) (uiop:getenv name))
  (:method ((name symbol)) (symbol-value name)))

(defgeneric (setf setting) (value name)
  (:method (value (name string))
    (if value
        (setf (uiop:getenv name) value)
        (unsetenv name))
    value)
  (:method (value (name symbol)) (setf (symbol-value name) value)))

(defun override (name value)
  (unless (assoc name *saved* :test #'equal)
    (push (cons name (setting name)) *saved*))
  (setf (setting name) value))

(defun restore-overrides ()
  (loop :for (name . value) :in (shiftf *saved* '()) :do (setf (setting name) value)))
