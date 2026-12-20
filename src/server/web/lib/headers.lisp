(defpackage #:koya-server/web/lib/headers
  (:use #:cl)
  (:import-from #:lack-mw #:cache-control-middleware #:cors-middleware)
  (:import-from #:lack/util #:funcall-with-cb)
  (:import-from #:koya-server/web/lib/http #:over-https-p)
  (:export #:nosniff-middleware
           #:admin-ui-headers-middleware
           #:default-cache-control-middleware
           #:delivery-cors-middleware))
(in-package #:koya-server/web/lib/headers)

(defun headers-middleware (&rest headers)
  (lambda (app)
    (lambda (env)
      (funcall-with-cb app env
                       (lambda (response)
                         (destructuring-bind (status answer-headers &rest body) response
                           (list* status (append headers answer-headers) body)))))))

(defun nosniff-middleware ()
  (headers-middleware :x-content-type-options "nosniff"))

(defun admin-ui-headers-middleware ()
  (apply #'headers-middleware
         :content-security-policy "frame-ancestors 'none'"
         :x-frame-options "DENY"
         :referrer-policy "same-origin"
         (and (over-https-p) (list :strict-transport-security "max-age=15552000"))))

(defun default-cache-control-middleware ()
  (cache-control-middleware
   :rules '(("/assets/" "public, max-age=31536000, immutable" :status (200)))
   :default "no-store"))

(defun delivery-cors-middleware ()
  (cors-middleware
   :origin "*"
   :allow-methods '("GET")
   :allow-headers '("Authorization")
   :max-age 86400))
