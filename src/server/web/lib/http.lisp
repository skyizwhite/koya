(defpackage #:koya-server/web/lib/http
  (:use #:cl)
  (:import-from #:hsx #:hsx)
  (:import-from #:ningle
                #:*request* #:*response* #:process-response)
  (:import-from #:lack/request #:request-content #:request-body-parameters)
  (:import-from #:lack/response #:response-status #:response-headers)
  (:import-from #:koya-core/json
                #:parse-json #:to-json #:jobject #:json-null #:json-null-p)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:koya-core/schema
                #:schema-error #:schema-error-message)
  (:import-from #:koya-core/case
                #:jvalue->data)
  (:import-from #:koya-core/validate
                #:validation-error #:validation-error-details)
  (:import-from #:koya-server/domain/errors
                #:koya-error #:koya-error-code #:koya-error-message #:koya-error-details
                #:not-found #:conflict #:invalid-input #:rejected #:too-large)
  (:import-from #:koya-server/usecases/system #:dev-mode-p #:public-url)
  (:import-from #:lack-mw #:recovery-middleware)
  (:import-from #:koya-server/web/lib/request-log #:log-unhandled)
  (:import-from #:quri
                #:uri #:uri-scheme #:uri-host #:uri-port #:uri-error)
  (:import-from #:babel
                #:octets-to-string #:string-to-octets)
  (:import-from #:alexandria
                #:read-stream-content-into-byte-vector)
  (:export #:internal-error
           #:api-recovery-middleware
           #:plain-printing-middleware
           #:+temporary-file-header+
           #:temporary-file-middleware
           #:over-https-p
           #:make-json-app
           #:fail-api
           #:read-json-object
           #:read-json-body
           #:refuse-unknown-parts
           #:path-param
           #:param
           #:param-sent-p
           #:integer-param
           #:integer-text
           #:redirect-to
           #:body-field
           #:body-data
           #:form-field
           #:form-values
           #:form-list
           #:uploaded-files
           #:origin-allowed-p
           #:error-object
           #:json-response
           #:no-endpoint
           #:error-status
           #:set-response-status
           #:set-response-header
           #:send-to
           #:replace-url))
(in-package #:koya-server/web/lib/http)

(define-condition api-error (error)
  ((status :initarg :status :reader api-error-status)
   (code :initarg :code :reader api-error-code)
   (message :initarg :message :reader api-error-message)
   (details :initarg :details :initform nil :reader api-error-details))
  (:report (lambda (c s) (format s "~a ~a: ~a" (api-error-status c) (api-error-code c) (api-error-message c)))))

(defun fail-api (status code message &optional details)
  (error 'api-error :status status :code code :message message :details details))

(defun error-object (code message &optional details)
  (let ((err (jobject "code" code "message" message)))
    (when details (setf (gethash "details" err) details))
    (jobject "error" err)))

(defun json-response (status object &rest headers)
  (list status
        (list* :content-type "application/json; charset=utf-8" headers)
        (list (to-json object))))

(defun no-endpoint ()
  (error-object "not_found" "No such endpoint"))

(defun error-status (condition)
  (etypecase condition
    (not-found 404)
    (conflict 409)
    (invalid-input 400)
    (rejected 422)
    (too-large 413)))

(defun validation-details (errors)
  (map 'vector (lambda (e) (jobject "field" (getf e :field) "code" (getf e :code) "message" (getf e :message)))
       errors))

(defclass json-app (ningle:app) ())

(defun make-json-app ()
  (make-instance 'json-app))

(defun internal-error (condition)
  (json-response 500 (error-object "internal_error"
                                   (if (dev-mode-p) (princ-to-string condition) "Internal server error"))))

(defun api-recovery-middleware ()
  (recovery-middleware :logger nil
                       :on-error (lambda (condition env) (declare (ignore env)) (internal-error condition))))

(defun plain-printing-middleware ()
  (lambda (app)
    (lambda (env)
      (let ((*print-readably* nil))
        (funcall app env)))))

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

(defmethod lack/component:call :around ((app json-app) env)
  (block answered
    (handler-bind ((error (lambda (e)
                            (log-unhandled e env)
                            (return-from answered (internal-error e)))))
      (answer-known-errors (lambda () (call-next-method))))))

(defun answer-known-errors (call)
  (handler-case (funcall call)
    (api-error (e)
      (json-response (api-error-status e)
                     (error-object (api-error-code e) (api-error-message e) (api-error-details e))))
    (koya-error (e)
      (json-response (error-status e)
                     (error-object (koya-error-code e) (koya-error-message e) (koya-error-details e))))
    (schema-error (e)
      (json-response 400 (error-object "invalid_schema" (schema-error-message e))))
    (validation-error (e)
      (json-response 422 (error-object "validation_failed" "Content is invalid"
                                       (validation-details (validation-error-details e)))))))

(defun set-response-status (status)
  (setf (response-status *response*) status))

(defun set-response-header (name value)
  (setf (getf (response-headers *response*) name) value))

(defun header-url (url)
  (with-output-to-string (out)
    (loop :for char :across url
          :do (if (< (char-code char) 128)
                  (write-char char out)
                  (loop :for octet :across (string-to-octets (string char) :encoding :utf-8)
                        :do (format out "%~2,'0X" octet))))))

(defun send-to (url)
  (set-response-header :n-redirect (header-url url))
  (hsx (<>)))

(defun replace-url (url)
  (set-response-header :n-replace-url (header-url url))
  nil)

(defun request-octets ()
  (request-content *request*))

(defmethod process-response :around ((app json-app) result)
  (set-response-header :content-type "application/json; charset=utf-8")
  (call-next-method app (if (stringp result) result (to-json result))))

(defun read-json-object ()
  (let* ((text (handler-case (octets-to-string (request-octets) :encoding :utf-8)
                 (error () (fail-api 400 "bad_json" "Request body is not valid JSON"))))
         (value (if (zerop (length (string-trim '(#\Space #\Newline #\Return #\Tab) text)))
                    (jobject)
                    (handler-case (parse-json text)
                      (error () (fail-api 400 "bad_json" "Request body is not valid JSON"))))))
    (unless (hash-table-p value)
      (fail-api 400 "bad_json" "Request body must be a JSON object"))
    value))

(defun read-json-body (&rest keys)
  (let ((value (read-json-object)))
    (refuse-unknown (loop :for key :being :the :hash-keys :of value :collect key) keys)
    value))

(defun refuse-unknown (given taken)
  (dolist (name given)
    (unless (member name taken :test #'equal)
      (fail-api 400 "bad_request" (format nil "~s is not a key this request takes" name)))))

(defun refuse-unknown-parts (&rest names)
  (refuse-unknown (mapcar #'car (request-body-parameters *request*)) names))

(defun path-param (params key)
  (cdr (assoc key params)))

(defun param (params name)
  (let ((v (cdr (assoc name params :test #'equal))))
    (and (stringp v) (not (blank-p v)) v)))

(defun param-sent-p (params name)
  (and (assoc name params :test #'equal) t))

(defun integer-text (text)
  (and text (handler-case (parse-integer text) (parse-error () nil))))

(defun integer-param (params name)
  (integer-text (param params name)))

(defun redirect-to (path &optional (status 303))
  (set-response-header :location (header-url path))
  (set-response-status status)
  nil)

(defun body-field (body name &optional default)
  (multiple-value-bind (v found) (gethash name body)
    (if found v default)))

(defun body-data (body &key nullable)
  (let ((data (body-field body "data" json-null)))
    (cond ((hash-table-p data) (values (jvalue->data data) t))
          ((and nullable (json-null-p data)) (values nil nil))
          (nullable (fail-api 400 "bad_request" "\"data\" must be an object or null"))
          (t (fail-api 400 "bad_request" "\"data\" must be an object")))))

(defun form-field (params name)
  (let ((v (cdr (assoc name params :test #'equal))))
    (and (stringp v) (plusp (length (string-trim " " v))) (string-trim " " v))))

(defun form-values (params name)
  (loop :for (k . v) :in params
        :when (and (stringp k) (string= k name)) :collect v))

(defun form-list (params name)
  (loop :for value :in (form-values params name)
        :when (stringp value)
          :append (remove "" (uiop:split-string value :separator ",") :test #'string=)))

(defun uploaded-files (params name)
  (loop :for (k . v) :in params
        :when (and (equal k name) (consp v) (streamp (first v)))
          :collect (destructuring-bind (stream &optional filename content-type) v
                     (list (read-stream-content-into-byte-vector stream) filename content-type))))

(defun origin-key (url)
  (let ((u (handler-case (uri (string-trim " " url)) (uri-error () nil))))
    (and u (uri-host u)
         (let* ((scheme (string-downcase (or (uri-scheme u) "")))
                (port (uri-port u))
                (default (cond ((string= scheme "https") 443) ((string= scheme "http") 80))))
           (string-downcase
            (if (or (null port) (eql port default))
                (uri-host u)
                (format nil "~a:~a" (uri-host u) port)))))))

(defun host-key (host)
  (let ((host (string-downcase (string-trim " " (or host "")))))
    (dolist (suffix '(":80" ":443") host)
      (let ((n (- (length host) (length suffix))))
        (when (and (plusp n) (string= host suffix :start1 n))
          (return (subseq host 0 n)))))))

(defun over-https-p ()
  (and (>= (length (public-url)) 8) (string-equal "https://" (public-url) :end2 8)))

(defun origin-allowed-p (origin referer host &optional (base (public-url)))
  (let ((source (or origin referer)))
    (or (null source)
        (let ((key (origin-key source)))
          (and key
               (or (string= key (host-key host))
                   (let ((base-key (origin-key base))) (and base-key (string= key base-key)))))))))
