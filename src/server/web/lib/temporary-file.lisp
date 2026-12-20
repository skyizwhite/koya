(defpackage #:koya-server/web/lib/temporary-file
  (:use #:cl)
  (:export #:+temporary-file-header+
           #:temporary-file-middleware))
(in-package #:koya-server/web/lib/temporary-file)

(defparameter +temporary-file-header+ :x-koya-temporary-file)

(defun temporary-file-middleware ()
  (lambda (app)
    (lambda (env)
      (let ((response (funcall app env)))
        (if (and (listp response) (getf (second response) +temporary-file-header+))
            (destructuring-bind (status headers file) response
              (remf headers +temporary-file-header+)
              (lambda (responder)
                (unwind-protect (funcall responder (list status headers file))
                  (uiop:delete-file-if-exists file))))
            response)))))
