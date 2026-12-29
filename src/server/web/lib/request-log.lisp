(defpackage #:koya-server/web/lib/request-log
  (:use #:cl)
  (:import-from #:babel #:string-size-in-octets)
  (:import-from #:lack/util #:content-length #:funcall-with-cb)
  (:import-from #:koya-server/log #:log-info #:log-error)
  (:export #:log-unhandled
           #:error-log-middleware
           #:access-log-middleware))
(in-package #:koya-server/web/lib/request-log)

(defparameter +frames-logged+ 40)

(defun frame-names ()
  (let ((names '())
        (*package* (find-package :keyword))
        (*print-pretty* nil))
    (sb-debug:map-backtrace
     (lambda (frame)
       (push (prin1-to-string (sb-di:debug-fun-name (sb-di:frame-debug-fun frame))) names))
     :count +frames-logged+)
    (nreverse names)))

(defun condition-text (condition)
  (handler-case (let ((*print-length* 50) (*print-level* 5) (*print-circle* t))
                  (princ-to-string condition))
    (error () (format nil "a ~a that cannot be printed" (type-of condition)))))

(defun without-query (url)
  (and url (subseq url 0 (position #\? url))))

(defun request-path (env)
  (without-query (or (getf env :request-uri) "")))

(defun log-unhandled (condition env)
  (log-error :koya.http "~a ~a: ~a~%~{  ~a~%~}"
             (getf env :request-method) (request-path env) (condition-text condition) (frame-names)))

(defun error-log-middleware ()
  (lambda (app)
    (lambda (env)
      (handler-bind ((error (lambda (condition) (log-unhandled condition env))))
        (funcall app env)))))

(defun part-size (part)
  (if (stringp part) (string-size-in-octets part :encoding :utf-8) (length part)))

(defun answer-size (response)
  (destructuring-bind (status headers &optional body) response
    (declare (ignore status))
    (if (and (listp body) (null (getf headers :content-length)))
        (reduce #'+ body :key #'part-size)
        (content-length response))))

(defun milliseconds-since (start)
  (/ (- (get-internal-real-time) start) (/ internal-time-units-per-second 1000)))

(defun access-line (env response start)
  (let ((headers (getf env :headers)))
    (format nil "~a ~a ~a ~aB ~,1fms \"~:[-~;~:*~a~]\" \"~:[-~;~:*~a~]\""
            (getf env :request-method) (request-path env) (first response) (answer-size response)
            (milliseconds-since start)
            (without-query (gethash "referer" headers)) (gethash "user-agent" headers))))

(defun access-log-middleware ()
  (lambda (app)
    (lambda (env)
      (let ((start (get-internal-real-time)))
        (funcall-with-cb app env
                         (lambda (response)
                           (log-info :koya.access "~a" (access-line env response start))
                           response))))))
