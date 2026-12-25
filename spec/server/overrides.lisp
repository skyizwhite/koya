(defpackage #:koya-spec/server/overrides
  (:use #:cl)
  (:import-from #:sb-posix #:unsetenv)
  (:export #:override #:restore-overrides #:with-env))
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

(defmacro with-env ((&rest bindings) &body body)
  (let ((saved (gensym)))
    `(let ((,saved (list ,@(loop :for (name) :in bindings :collect `(cons ,name (setting ,name))))))
       ,@(loop :for (name value) :in bindings :collect `(setf (setting ,name) ,value))
       (unwind-protect (progn ,@body)
         (loop :for (name . value) :in ,saved :do (setf (setting name) value))))))
