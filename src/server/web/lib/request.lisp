(defpackage #:koya-server/web/lib/request
  (:use #:cl)
  (:import-from #:http-body)
  (:import-from #:lack/request
                #:make-request #:request-body-parameters #:request-content-length #:request-content-type
                #:request-has-body-p #:request-raw-body)
  (:export #:make-readable-request))
(in-package #:koya-server/web/lib/request)

(defun check-body (request)
  (let ((type (request-content-type request))
        (body (request-raw-body request)))
    (when (and type body (request-has-body-p request) (null (request-body-parameters request)))
      (http-body:parse type (request-content-length request) body)
      (file-position body 0))))

(defun make-readable-request (env)
  (let ((request (make-request env)))
    (check-body request)
    request))
