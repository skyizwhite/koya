(defpackage #:koya-server/web/lib/middlewares
  (:use #:cl)
  (:import-from #:lack-mw
                #:cache-control-middleware #:cors-middleware #:body-limit-middleware)
  (:import-from #:lack/util #:funcall-with-cb)
  (:import-from #:lack/request #:make-request)
  (:import-from #:lack/middleware/session/state/cookie #:cookie-state #:extract-sid)
  (:import-from #:koya-server/domain/media #:+max-upload-bytes+)
  (:import-from #:koya-core/json #:json-values-within-p)
  (:import-from #:circular-streams #:circular-input-stream #:make-circular-input-stream)
  (:import-from #:alexandria #:starts-with-subseq)
  (:import-from #:babel #:string-to-octets #:octets-to-string)
  (:import-from #:cl-ppcre #:scan-to-strings)
  (:export #:+temporary-file-header+
           #:temporary-file-middleware
           #:default-cache-control-middleware
           #:nosniff-middleware
           #:headers-middleware
           #:delivery-cors-middleware
           #:max-body-middleware
           #:public-body-middleware
           #:readable-body-middleware
           #:body-values-middleware
           #:session-cookie-renewal-middleware
           #:plain-printing-middleware
           #:make-cookie-header-state
           #:+max-body-bytes+
           #:+max-public-body-bytes+
           #:+max-body-values+))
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

(defparameter +max-body-values+ 100000)

(defun count-of (octets delimiter)
  (loop :with count := 0
        :for start := (search delimiter octets) :then (search delimiter octets :start2 (+ start (length delimiter)))
        :while start
        :do (incf count)
        :finally (return count)))

(defun form-fields-within-p (octets limit)
  (< (+ (count 38 octets) (count 59 octets)) limit))

(defun parts-within-p (content-type octets limit)
  (let ((boundary (aref (nth-value 1 (scan-to-strings "(?i)boundary=\"?([^\";]+)" content-type)) 0)))
    (<= (count-of octets (string-to-octets (format nil "--~a" boundary))) (1+ limit))))

(defun json-start-p (octets)
  (member (find-if-not (lambda (octet) (member octet '(9 10 13 32))) octets) '(91 123)))

(defun json-within-p (octets limit)
  (or (not (json-start-p octets))
      (handler-case (json-values-within-p octets limit)
        (error ()
          (handler-case (json-values-within-p (octets-to-string octets :encoding :latin-1) limit)
            (error () t))))))

(defun body-values-within-p (content-type octets limit)
  (let ((type (string-downcase (or content-type ""))))
    (cond ((starts-with-subseq "multipart/" type)
           (or (not (search "boundary=" type)) (parts-within-p content-type octets limit)))
          ((starts-with-subseq "application/x-www-form-urlencoded" type)
           (form-fields-within-p octets limit))
          (t (json-within-p octets limit)))))

(defun too-many-values-response (env)
  (let ((message (format nil "Request body holds more than ~:d values" +max-body-values+)))
    (refusal env 413 message "application/json; charset=utf-8"
             (format nil "{\"error\":{\"code\":\"too_large\",\"message\":\"~a\"}}" message))))

(defun read-body (stream length)
  (let* ((octets (make-array length :element-type '(unsigned-byte 8)))
         (end (read-sequence octets stream)))
    (file-position stream 0)
    (if (= end length) octets (subseq octets 0 end))))

(defun body-values-middleware ()
  (lambda (app)
    (lambda (env)
      (let* ((raw-body (getf env :raw-body))
             (chunked (gethash "transfer-encoding" (getf env :headers)))
             (content-length (and (not chunked) (getf env :content-length))))
        (if (or (null raw-body) (and content-length (<= content-length +max-body-values+)))
            (funcall app env)
            (let* ((stream (if (typep raw-body 'circular-input-stream) raw-body (make-circular-input-stream raw-body)))
                   (octets (read-body stream (or content-length (1+ +max-body-bytes+)))))
              (if (or (<= (length octets) +max-body-values+)
                      (body-values-within-p (getf env :content-type) octets +max-body-values+))
                  (funcall app (list* :raw-body stream env))
                  (too-many-values-response env))))))))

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
