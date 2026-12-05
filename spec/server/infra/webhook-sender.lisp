(defpackage #:koya-spec/server/infra/webhook-sender
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/webhook-sender)
  (:import-from #:koya-server/usecases/ports/webhooks #:send-webhook #:resolve-host)
  (:import-from #:koya-spec/server/fake-webhooks #:*webhook-sender*)
  (:import-from #:usocket
                #:socket-listen #:socket-accept #:socket-stream #:socket-close #:get-local-port
                #:wait-for-input)
  (:import-from #:bordeaux-threads-2 #:make-thread #:join-thread))
(in-package #:koya-spec/server/infra/webhook-sender)

(defun crlf (stream control &rest args)
  (apply #'format stream control args)
  (write-char #\Return stream) (write-char #\Newline stream))

(defun header (lines name)
  (let ((line (find-if (lambda (l) (and (> (length l) (length name))
                                        (string-equal name l :end2 (length name))
                                        (char= (char l (length name)) #\:)))
                       lines)))
    (and line (string-trim " " (subseq line (1+ (length name)))))))

(defun answer-body (stream framing body keep-open)
  (flet ((end-head ()
           (unless keep-open (crlf stream "Connection: close"))
           (crlf stream "")))
    (ecase framing
      (:none
       (end-head))
      (:length
       (crlf stream "Content-Length: ~a" (length body))
       (end-head)
       (write-string body stream))
      ((:until-close :http/1.0)
       (end-head)
       (force-output stream)
       (write-string body stream))
      (:chunked
       (crlf stream "Transfer-Encoding: chunked")
       (end-head)
       (crlf stream "~x" (length body))
       (crlf stream "~a" body)
       (crlf stream "0")
       (crlf stream "")))))

(defun closed-by-caller-p (connection)
  (let ((deadline (+ (get-universal-time) 15)))
    (loop :until (or (wait-for-input connection :timeout 1 :ready-only t)
                     (> (get-universal-time) deadline)))
    (and (wait-for-input connection :timeout 0 :ready-only t)
         (null (read-char (socket-stream connection) nil nil)))))

(defun read-request (stream)
  (let ((lines (loop :for line := (string-right-trim '(#\Return) (read-line stream nil ""))
                     :until (string= line "")
                     :collect line)))
    (dotimes (i (parse-integer (or (header lines "Content-Length") "0")))
      (read-char stream))
    lines))

(defun receive-once (host &key (status "200 OK") location (framing :length) (body "ok") keep-open)
  (let* ((listener (socket-listen host 0 :reuse-address t :element-type 'character))
         (port (get-local-port listener)))
    (values port
            (make-thread
             (lambda ()
               (unwind-protect
                    (let* ((connection (socket-accept listener))
                           (stream (socket-stream connection))
                           (lines (read-request stream)))
                      (crlf stream "~:[HTTP/1.1~;HTTP/1.0~] ~a" (eq framing :http/1.0) status)
                      (when location (crlf stream "Location: ~a" location))
                      (crlf stream "Content-Type: text/plain")
                      (answer-body stream framing body keep-open)
                      (force-output stream)
                      (let ((closed (and keep-open (closed-by-caller-p connection))))
                        (socket-close connection)
                        (values lines closed)))
                 (socket-close listener)))))))

(defun ipv6-here-p ()
  (let ((listener (handler-case (socket-listen "::1" 0) (error () nil))))
    (when listener (socket-close listener) t)))

(deftest plain-http-connects-to-the-checked-address
  (let ((*webhook-sender* nil))
    (dolist (case (cons '("127.0.0.1" #(127 0 0 1))
                        (if (ipv6-here-p)
                            '(("::1" #(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1)))
                            (progn (skip "No IPv6 on this machine, so no call over it") '()))))
      (destructuring-bind (host address) case
        (multiple-value-bind (port receiver) (receive-once host)
          (let ((url (format nil "http://receiver.invalid:~a/hook?x=1" port)))
            (multiple-value-bind (status body failure) (send-webhook url "{}" '(("X-KOYA-WEBHOOK-KEY" . "k")) address)
              (let ((lines (join-thread receiver)))
                (ok (null failure) host)
                (ok (eql status 200))
                (ok (equal body "ok"))
                (ok (string= (first lines) "POST /hook?x=1 HTTP/1.1") "the path and query are the URL's")
                (ok (string= (header lines "Host") (format nil "receiver.invalid:~a" port))
                    "the name the URL gives, never looked up")
                (ok (string= (header lines "X-KOYA-WEBHOOK-KEY") "k"))))))))))

(deftest a-redirect-is-the-answer
  (let ((*webhook-sender* nil))
    (flet ((answer (status &optional location)
             (multiple-value-bind (port receiver) (receive-once "127.0.0.1" :status status :location location)
               (multiple-value-prog1
                   (send-webhook (format nil "http://receiver.invalid:~a/hooks/v1?x=1" port) "{}" '() #(127 0 0 1))
                 (join-thread receiver)))))
      (multiple-value-bind (status body failure location) (answer "302 Found" "https://www.example.com/hook")
        (declare (ignore body))
        (ok (eql status 302) "not followed")
        (ok (null failure) "it is an answer, not a failure to send")
        (ok (equal location "https://www.example.com/hook") "and where it pointed is handed back"))
      (multiple-value-bind (status body failure location) (answer "308 Permanent Redirect" "/hooks/v2")
        (declare (ignore body failure))
        (ok (eql status 308))
        (ok (search "://receiver.invalid:" location) "a relative Location is read against the URL, not the address")
        (ok (search "/hooks/v2" location)))
      (multiple-value-bind (status body failure location) (answer "304 Not Modified")
        (declare (ignore body failure))
        (ok (eql status 304))
        (ok (null location) "a 3xx that is not a redirect points nowhere")))))

(deftest an-answer-is-read-however-its-length-is-told
  (let ((*webhook-sender* nil))
    (dolist (framing '(:length :http/1.0 :until-close :chunked))
      (dolist (case '(("200 OK" 200 "received") ("404 Not Found" 404 "no such hook") ("500 Internal Server Error" 500 "broken")))
        (destructuring-bind (status code body) case
          (multiple-value-bind (port receiver) (receive-once "127.0.0.1" :status status :framing framing :body body)
            (multiple-value-bind (got-status got-body failure)
                (send-webhook (format nil "http://receiver.invalid:~a/hook" port) "{}" '() #(127 0 0 1))
              (join-thread receiver)
              (testing (format nil "~(~a~), ~a" framing code)
                (ok (null failure) "an answer that ends when the connection closes is an answer too")
                (ok (eql got-status code))
                (ok (equal got-body body))))))))))

(deftest an-answer-on-a-connection-left-open-is-read-and-the-connection-closed
  (let ((*webhook-sender* nil))
    (dolist (case '(("204 No Content" :none 204 "")
                    ("304 Not Modified" :none 304 "")
                    ("200 OK" :length 200 "received")
                    ("200 OK" :chunked 200 "received")
                    ("500 Internal Server Error" :length 500 "broken")))
      (destructuring-bind (status framing code body) case
        (multiple-value-bind (port receiver)
            (receive-once "127.0.0.1" :status status :framing framing :body body :keep-open t)
          (multiple-value-bind (got-status got-body failure)
              (send-webhook (format nil "http://receiver.invalid:~a/hook" port) "{}" '() #(127 0 0 1))
            (multiple-value-bind (lines closed) (join-thread receiver)
              (declare (ignore lines))
              (testing (format nil "~a, ~(~a~)" code framing)
                (ok (null failure) "an answer with no body to wait for is not waited on until the connection closes")
                (ok (eql got-status code))
                (ok (equal got-body body))
                (ok closed "the connection is closed once its answer is read, never kept for the next call")))))))))

(deftest a-call-that-gets-no-answer-is-a-failure
  (let ((*webhook-sender* nil))
    (testing "a refused connection"
      (let* ((listener (socket-listen "127.0.0.1" 0 :reuse-address t))
             (port (get-local-port listener)))
        (socket-close listener)
        (multiple-value-bind (status body failure)
            (send-webhook (format nil "http://receiver.invalid:~a/hook" port) "{}" '() #(127 0 0 1))
          (ok (null status) "has no status")
          (ok (null body))
          (ok (and (stringp failure) (plusp (length failure))) "and says what went wrong"))))
    (testing "a receiver that never answers"
      (let* ((listener (socket-listen "127.0.0.1" 0 :reuse-address t :element-type 'character))
             (port (get-local-port listener))
             (receiver (make-thread
                        (lambda ()
                          (unwind-protect
                               (let ((connection (socket-accept listener)))
                                 (read-request (socket-stream connection))
                                 (prog1 (closed-by-caller-p connection) (socket-close connection)))
                            (socket-close listener)))))
             (start (get-universal-time)))
        (multiple-value-bind (status body failure)
            (send-webhook (format nil "http://receiver.invalid:~a/hook" port) "{}" '() #(127 0 0 1))
          (ok (null status) "is given up")
          (ok (null body))
          (ok (and (stringp failure) (plusp (length failure))) "as a failure")
          (ok (<= (- (get-universal-time) start) 12) "once the wait for an answer runs out, not left to hang")
          (ok (join-thread receiver) "and the connection is closed"))))))

(deftest a-name-that-does-not-resolve-has-no-address
  (let ((*webhook-sender* nil))
    (ok (null (resolve-host "nowhere.invalid")))))

