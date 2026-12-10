(defpackage #:koya-server/web/lib/middlewares
  (:use #:cl)
  (:import-from #:lack-mw
                #:with-args #:*mw-cache-control* #:*mw-cors* #:*mw-body-limit*)
  (:import-from #:lack/util #:funcall-with-cb)
  (:import-from #:lack/request #:make-request)
  (:import-from #:lack/middleware/session/state/cookie #:cookie-state #:extract-sid)
  (:import-from #:koya-server/domain/media #:+max-upload-bytes+)
  (:export #:+temporary-file-header+
           #:*mw-temporary-file*
           #:*mw-default-cache-control*
           #:*mw-nosniff*
           #:adding-headers
           #:*mw-delivery-cors*
           #:*mw-max-body*
           #:*mw-public-body*
           #:*mw-readable-body*
           #:*mw-session-cookie-renewal*
           #:*mw-plain-printing*
           #:make-cookie-header-state
           #:+max-body-bytes+
           #:+max-public-body-bytes+))
(in-package #:koya-server/web/lib/middlewares)

(defparameter *mw-plain-printing*
  (lambda (app)
    (lambda (env)
      (let ((*print-readably* nil))
        (funcall app env)))))

(defparameter *mw-session-cookie-renewal*
  (lambda (app)
    (lambda (env)
      (let ((session (getf env :lack.session)))
        (when (and session (plusp (hash-table-count session)))
          (setf (getf (getf env :lack.session.options) :new-session) t)))
      (funcall app env))))

(defstruct (cookie-header-state (:include cookie-state)))

(defmethod extract-sid ((state cookie-header-state) env)
  (call-next-method state (list :headers (getf env :headers))))

(defparameter *mw-default-cache-control*
  (with-args *mw-cache-control*
    :rules '(("/assets/" "public, max-age=31536000, immutable" :status (200)))
    :default "no-store"))

(defun adding-headers (&rest headers)
  (lambda (app)
    (lambda (env)
      (funcall-with-cb app env
                       (lambda (response)
                         (destructuring-bind (status answer-headers &rest body) response
                           (list* status (append headers answer-headers) body)))))))

(defparameter *mw-nosniff* (adding-headers :x-content-type-options "nosniff"))

(defparameter *mw-delivery-cors*
  (with-args *mw-cors*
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

(defun body-limit (bytes)
  (with-args *mw-body-limit* :max-size bytes :on-error (too-large-response bytes)))

(defparameter *mw-max-body* (body-limit +max-body-bytes+))

(defparameter *mw-public-body* (body-limit +max-public-body-bytes+))

(defun unreadable-body-response (env)
  (let ((message "Request body could not be read"))
    (refusal env 400 message "text/plain; charset=utf-8" message)))

(defparameter *mw-readable-body*
  (lambda (app)
    (lambda (env)
      (if (handler-case (progn (make-request env) t)
            (error () nil))
          (funcall app env)
          (unreadable-body-response env)))))

(defparameter +temporary-file-header+ :x-koya-temporary-file)

(defparameter *mw-temporary-file*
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
