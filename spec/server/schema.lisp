(defpackage #:koya-spec/server/schema
  (:use #:cl)
  (:import-from #:koya-server/usecases/schema #:replace-schema #:load-schema)
  (:import-from #:koya-server/usecases/ports/settings #:get-setting #:set-setting #:delete-setting)
  (:export #:with-schema
           #:with-two-factor
           #:turn-on-two-factor))
(in-package #:koya-spec/server/schema)

(defun turn-on-two-factor ()
  (set-setting "totp_secret" "JBSWY3DPEHPK3PXP"))

(defun call-with-two-factor (thunk)
  (let ((on (get-setting "totp_secret")))
    (unless on (turn-on-two-factor))
    (unwind-protect (funcall thunk)
      (unless on (delete-setting "totp_secret")))))

(defmacro with-two-factor (&body body)
  `(call-with-two-factor (lambda () ,@body)))

(defmacro with-schema ((space schema) &body body)
  (let ((before (gensym)) (name (gensym)))
    `(let* ((,name ,space)
            (,before (load-schema ,name)))
       (with-two-factor (replace-schema ,name ,schema))
       (unwind-protect (progn ,@body)
         (with-two-factor (replace-schema ,name ,before))))))
