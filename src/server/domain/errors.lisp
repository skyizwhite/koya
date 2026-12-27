(defpackage #:koya-server/domain/errors
  (:use #:cl)
  (:import-from #:koya-core/text #:text #:render)
  (:import-from #:koya-core/validate #:validation-error #:validation-error-details)
  (:export #:koya-error
           #:koya-error-code
           #:koya-error-text
           #:koya-error-message
           #:koya-error-details
           #:not-found
           #:conflict
           #:invalid-input
           #:rejected
           #:too-large
           #:fail
           #:failure-text))
(in-package #:koya-server/domain/errors)

(define-condition koya-error (error)
  ((code :initarg :code :reader koya-error-code)
   (text :initarg :text :reader koya-error-text)
   (details :initarg :details :initform nil :reader koya-error-details))
  (:report (lambda (c s) (write-string (koya-error-message c) s))))

(defun koya-error-message (condition)
  (render (koya-error-text condition)))

(define-condition not-found (koya-error) ()
  (:default-initargs :code "not_found"))

(define-condition conflict (koya-error) ()
  (:default-initargs :code "conflict"))

(define-condition invalid-input (koya-error) ()
  (:default-initargs :code "bad_request"))

(define-condition rejected (koya-error) ()
  (:default-initargs :code "rejected"))

(define-condition too-large (koya-error) ()
  (:default-initargs :code "too_large"))

(defun fail (kind text &rest initargs &key code details)
  (declare (ignore code details))
  (apply #'error kind :text text initargs))

(defun failure-text (condition)
  (typecase condition
    (validation-error
     (text "~{~a~^, ~}" (mapcar (lambda (e) (text "~a ~a" (getf e :field) (getf e :message)))
                                (validation-error-details condition))))
    (koya-error (koya-error-text condition))
    (t (princ-to-string condition))))
