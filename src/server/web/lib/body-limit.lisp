(defpackage #:koya-server/web/lib/body-limit
  (:use #:cl)
  (:import-from #:lack-mw #:body-limit-middleware #:mw-except)
  (:import-from #:koya-server/domain/media #:+max-upload-bytes+)
  (:import-from #:koya-server/web/lib/auth #:session-env-owner-p)
  (:export #:max-body-middleware
           #:public-body-middleware
           #:guest-body-middleware
           #:+max-body-bytes+
           #:+max-public-body-bytes+))
(in-package #:koya-server/web/lib/body-limit)

(defparameter +max-body-bytes+ (+ +max-upload-bytes+ (* 1024 1024)))

(defparameter +max-public-body-bytes+ (* 64 1024))

(defun size-text (bytes)
  (if (zerop (mod bytes (* 1024 1024)))
      (format nil "~a MB" (floor bytes (* 1024 1024)))
      (format nil "~a KB" (floor bytes 1024))))

(defun too-large-response (bytes)
  (lambda (env)
    (let ((message (format nil "Request body is limited to ~a" (size-text bytes))))
      (flet ((answer (content-type body)
               (list 413 (list :content-type content-type :cache-control "no-store") (list body))))
        (if (equal (gethash "n-request" (getf env :headers)) "true")
            (answer "text/html; charset=utf-8" (format nil "<p class=\"text-sm text-danger\">~a</p>" message))
            (answer "application/json; charset=utf-8"
                    (format nil "{\"error\":{\"code\":\"too_large\",\"message\":\"~a\"}}" message)))))))

(defun limited-body-middleware (bytes)
  (body-limit-middleware :max-size bytes :on-error (too-large-response bytes)))

(defun max-body-middleware ()
  (limited-body-middleware +max-body-bytes+))

(defun public-body-middleware ()
  (limited-body-middleware +max-public-body-bytes+))

(defun guest-body-middleware ()
  (mw-except #'session-env-owner-p (public-body-middleware)))
