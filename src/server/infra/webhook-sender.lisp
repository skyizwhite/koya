(defpackage #:koya-server/infra/webhook-sender
  (:use #:cl)
  (:import-from #:dexador #:http-request-failed #:ignore-and-continue)
  (:import-from #:dexador.body #:decode-body)
  (:import-from #:usocket #:get-hosts-by-name)
  (:import-from #:quri #:uri #:make-uri #:uri-scheme #:uri-host #:uri-port #:uri-path #:uri-query
                #:merge-uris #:render-uri #:uri-error)
  (:import-from #:koya-server/domain/lib/address #:address-string)
  (:import-from #:koya-server/usecases/ports/webhooks
                #:send-webhook #:resolve-host))
(in-package #:koya-server/infra/webhook-sender)

(defun host-header (uri)
  (let ((port (uri-port uri)))
    (format nil "~a~@[:~a~]" (uri-host uri) (and port (/= port 80) port))))

(defun connection-target (url address headers)
  (let ((uri (uri url)))
    (if (and address (string-equal (uri-scheme uri) "http"))
        (values (make-uri :scheme "http" :host (address-string address) :port (uri-port uri)
                          :path (or (uri-path uri) "/") :query (uri-query uri))
                (cons (cons "Host" (host-header uri)) headers))
        (values url headers))))

(defun redirection (url status headers)
  (let ((location (and (member status '(301 302 303 307 308)) (gethash "location" headers))))
    (and location (handler-case (render-uri (merge-uris (uri location) (uri url))) (uri-error () nil)))))

(defparameter +call-seconds+ 15)

(defparameter +max-answer-bytes+ (* 64 1024))

(defun read-at-most (stream limit)
  (let ((bytes (make-array limit :element-type '(unsigned-byte 8))))
    (subseq bytes 0 (read-sequence bytes stream))))

(defun answer-body (stream status headers)
  (unwind-protect
       (decode-body (gethash "content-type" headers)
                    (if (member status '(100 101 204 304))
                        (make-array 0 :element-type '(unsigned-byte 8))
                        (read-at-most stream +max-answer-bytes+)))
    (close stream)))

(defmethod send-webhook (url payload headers address)
  (handler-case
      (sb-sys:with-deadline (:seconds +call-seconds+)
        (multiple-value-bind (target headers) (connection-target url address headers)
          (multiple-value-bind (stream status response-headers)
              (handler-bind ((http-request-failed #'ignore-and-continue))
                (dexador:request target :method :post
                                        :headers (list* '("Content-Type" . "application/json") '("User-Agent" . "koya") headers)
                                        :content payload :connect-timeout +call-seconds+ :read-timeout +call-seconds+ :max-redirects 0
                                        :want-stream t :force-binary t :use-connection-pool nil))
            (values status (answer-body stream status response-headers) nil (redirection url status response-headers)))))
    (sb-sys:deadline-timeout ()
      (values nil nil (format nil "No answer within ~a seconds" +call-seconds+)))
    (error (e)
      (values nil nil (princ-to-string e)))))

(defmethod resolve-host (host)
  (handler-case (get-hosts-by-name host)
    (error () '())))
