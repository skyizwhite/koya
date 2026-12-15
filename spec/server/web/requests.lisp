(defpackage #:koya-spec/server/web/requests
  (:use #:cl)
  (:import-from #:koya-server/web/app #:app)
  (:import-from #:lack/test #:testing-app #:request)
  (:import-from #:alexandria #:read-file-into-byte-vector)
  (:export #:send))
(in-package #:koya-spec/server/web/requests)

(defun answered (response)
  (if (functionp response)
      (let (answer)
        (funcall response
                 (lambda (given)
                   (destructuring-bind (status headers &optional body) given
                     (setf answer (list status headers
                                        (if (pathnamep body) (read-file-into-byte-vector body) body))))))
        answer)
      response))

(defun send (method path &key query headers content content-type)
  (multiple-value-bind (body status response-headers)
      (testing-app (lambda (env) (answered (funcall (app) env)))
        (request (format nil "http://localhost:3000~a~@[?~a~]" path query)
                 :method method :content content :max-redirects 0
                 :headers (reverse (append (and content-type (list (cons "content-type" content-type)))
                                           headers
                                           '(("host" . "localhost:3000"))))))
    (values status body response-headers)))
