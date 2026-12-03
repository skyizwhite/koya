(defpackage #:koya-server/infra/webhook-sender
  (:use #:cl)
  (:import-from #:dexador #:http-request-failed #:ignore-and-continue)
  (:import-from #:dexador.body #:decode-body)
  (:import-from #:usocket #:get-hosts-by-name)
  (:import-from #:quri #:uri #:make-uri #:uri-scheme #:uri-host #:uri-port #:uri-path #:uri-query
                #:merge-uris #:render-uri #:uri-error)
  (:import-from #:koya-server/domain/address #:address-string)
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

(defun read-octets (stream)
  (let ((octets (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0))
        (buffer (make-array 4096 :element-type '(unsigned-byte 8))))
    (loop :for end := (read-sequence buffer stream)
          :while (plusp end)
          :do (loop :for i :below end :do (vector-push-extend (aref buffer i) octets)))
    (coerce octets '(simple-array (unsigned-byte 8) (*)))))

(defun answer-body (stream headers)
  (unwind-protect (decode-body (gethash "content-type" headers) (read-octets stream))
    (close stream)))

(defmethod send-webhook (url payload headers address)
  (handler-case
      (multiple-value-bind (target headers) (connection-target url address headers)
        (multiple-value-bind (stream status response-headers)
            (handler-bind ((http-request-failed #'ignore-and-continue))
              (dexador:request target :method :post
                                      :headers (cons '("Content-Type" . "application/json") headers)
                                      :content payload :connect-timeout 5 :read-timeout 10 :max-redirects 0
                                      :want-stream t :force-binary t))
          (values status (answer-body stream response-headers) nil (redirection url status response-headers))))
    (error (e)
      (values nil nil (princ-to-string e)))))

(defmethod resolve-host (host)
  (handler-case (get-hosts-by-name host)
    (error () '())))
