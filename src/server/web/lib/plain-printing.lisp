(defpackage #:koya-server/web/lib/plain-printing
  (:use #:cl)
  (:export #:plain-printing-middleware))
(in-package #:koya-server/web/lib/plain-printing)

(defun plain-printing-middleware ()
  (lambda (app)
    (lambda (env)
      (let ((*print-readably* nil))
        (funcall app env)))))
