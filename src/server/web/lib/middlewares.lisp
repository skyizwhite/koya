(defpackage #:koya-server/web/lib/middlewares
  (:use #:cl)
  (:import-from #:lack-mw
                #:cache-control-middleware #:cors-middleware #:body-limit-middleware)
  (:import-from #:lack/util #:funcall-with-cb)
  (:import-from #:lack/request #:make-request)
  (:import-from #:lack/middleware/session/state/cookie #:cookie-state #:extract-sid)
  (:import-from #:koya-server/domain/media #:+max-upload-bytes+)
  (:export #:+temporary-file-header+
           #:temporary-file-middleware
           #:default-cache-control-middleware
           #:nosniff-middleware
           #:headers-middleware
           #:delivery-cors-middleware
           #:max-body-middleware
           #:public-body-middleware
           #:readable-body-middleware
           #:empty-body-middleware
           #:session-cookie-renewal-middleware
           #:plain-printing-middleware
           #:make-cookie-header-state
           #:+max-body-bytes+
           #:+max-public-body-bytes+))
(in-package #:koya-server/web/lib/middlewares)

(defun plain-printing-middleware ()
  (lambda (app)
    (lambda (env)
      (let ((*print-readably* nil))
        (funcall app env)))))

(defun session-cookie-renewal-middleware ()
  (lambda (app)
    (lambda (env)
      (let ((session (getf env :lack.session)))
        (when (and session (plusp (hash-table-count session)))
          (setf (getf (getf env :lack.session.options) :new-session) t)))
      (funcall app env))))

(defstruct (cookie-header-state (:include cookie-state)))

(defmethod extract-sid ((state cookie-header-state) env)
  (call-next-method state (list :headers (getf env :headers))))

(defun default-cache-control-middleware ()
  (cache-control-middleware
   :rules '(("/assets/" "public, max-age=31536000, immutable" :status (200)))
   :default "no-store"))

(defun headers-middleware (&rest headers)
  (lambda (app)
    (lambda (env)
      (funcall-with-cb app env
                       (lambda (response)
                         (destructuring-bind (status answer-headers &rest body) response
                           (list* status (append headers answer-headers) body)))))))

(defun nosniff-middleware ()
  (headers-middleware :x-content-type-options "nosniff"))

(defun delivery-cors-middleware ()
  (cors-middleware
   :origin "*"
   :allow-methods '("GET")
   :allow-headers '("Authorization")
   :max-age 86400))

(defparameter +max-body-bytes+ (+ +max-upload-bytes+ (* 1024 1024)))

(defparameter +max-public-body-bytes+ (* 64 1024))

(defun refusal (env status message content-type body)
  (flet ((answer (content-type body)
           (list status (list :content-type content-type :cache-control "no-store") (list body))))
    (if (equal (gethash "n-request" (getf env :headers)) "true")
        (answer "text/html; charset=utf-8" (format nil "<p class=\"text-sm text-danger\">~a</p>" message))
        (answer content-type body))))

(defun size-text (bytes)
  (if (zerop (mod bytes (* 1024 1024)))
      (format nil "~a MB" (floor bytes (* 1024 1024)))
      (format nil "~a KB" (floor bytes 1024))))

(defun too-large-response (bytes)
  (lambda (env)
    (let ((message (format nil "Request body is limited to ~a" (size-text bytes))))
      (refusal env 413 message "application/json; charset=utf-8"
               (format nil "{\"error\":{\"code\":\"too_large\",\"message\":\"~a\"}}" message)))))

(defun limited-body-middleware (bytes)
  (body-limit-middleware :max-size bytes :on-error (too-large-response bytes)))

(defun max-body-middleware ()
  (limited-body-middleware +max-body-bytes+))

(defun public-body-middleware ()
  (limited-body-middleware +max-public-body-bytes+))

(defun unreadable-body-response (env)
  (let ((message "Request body could not be read"))
    (refusal env 400 message "text/plain; charset=utf-8" message)))

(defun readable-body-middleware ()
  (lambda (app)
    (lambda (env)
      (if (handler-case (progn (make-request env) t)
            (error () nil))
          (funcall app env)
          (unreadable-body-response env)))))

(defun empty-body-middleware ()
  (lambda (app)
    (lambda (env)
      (funcall app (if (and (eql (getf env :content-length) 0) (getf env :content-type))
                       (list* :content-type nil env)
                       env)))))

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
