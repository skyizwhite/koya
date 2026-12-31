(defpackage #:koya-spec/dev/main
  (:use #:cl #:rove)
  (:import-from #:koya-dev #:start #:stop #:reload)
  (:import-from #:koya-dev/startup #:*answer-seconds*)
  (:import-from #:koya-server/infra/env #:setting-error)
  (:import-from #:koya-server/web/app #:*app*)
  (:import-from #:koya-server/log #:log-info)
  (:import-from #:koya-spec/server/logs #:logged)
  (:import-from #:koya-spec/server/overrides #:with-env)
  (:import-from #:koya-spec/server/places #:free-port)
  (:import-from #:dexador)
  (:import-from #:usocket))
(in-package #:koya-spec/dev/main)

(setup (setf *app* nil))

(teardown (setf *app* nil))

(defun quietly (function)
  (let ((result nil))
    (logged (lambda ()
              (let ((*standard-output* (make-broadcast-stream)))
                (setf result (funcall function)))))
    result))

(defun status (port)
  (handler-case (nth-value 1 (dexador:get (format nil "http://127.0.0.1:~a/health" port)
                                          :keep-alive nil :proxy nil :connect-timeout nil))
    (usocket:connection-refused-error () :refused)))

(deftest (the-server-logs-its-start-and-stop :marks (:slow))
  (let ((port (free-port)))
    (with-env (("KOYA_BASE_URL" (format nil "http://localhost:~a" port)) ("KOYA_PORT" (princ-to-string port)))
      (let ((log (logged (lambda () (start :db ":memory:") (stop)))))
        (ok (search (format nil "[INFO ] <KOYA.SERVER>: koya ~a starting on 127.0.0.1:~a"
                            (asdf:component-version (asdf:find-system "koya-server")) port)
                    log)
            "with the version it runs")
        (ok (search "[INFO ] <KOYA.SERVER>: server stopped" log))))))

(deftest a-bad-setting-stops-the-server-before-it-starts
  (with-env (("KOYA_BASE_URL" "https://cms.example.com") ("KOYA_PORT" "abc"))
    (ok (signals (start :db ":memory:") 'setting-error))))

(deftest (the-server-answers-once-start-returns :marks (:slow))
  (let ((port (free-port)))
    (with-env (("KOYA_BASE_URL" (format nil "http://localhost:~a" port)) ("KOYA_PORT" (princ-to-string port)))
      (flet ((status-at-once ()
               (start :db ":memory:")
               (unwind-protect
                    (status port)
                 (stop))))
        (ok (equal (quietly (lambda () (loop :repeat 3 :collect (status-at-once)))) '(200 200 200))
            "a request sent at once is answered, and so it is when the server is started again")))))

(deftest (a-server-that-does-not-answer-is-stopped :marks (:slow))
  (let ((port (free-port)))
    (with-env (("KOYA_BASE_URL" (format nil "http://localhost:~a" port)) ("KOYA_PORT" (princ-to-string port)))
      (flet ((outcome ()
               (handler-case (progn (start :db ":memory:") :started)
                 (error (e) (princ-to-string e)))))
        (let ((outcomes (quietly (lambda ()
                                   (unwind-protect
                                        (list (let ((*answer-seconds* 1/2))
                                                (setf *app* (lambda (env) (declare (ignore env)) (sleep 2) '(200 () ("late"))))
                                                (outcome))
                                              (progn (setf *app* nil) (outcome)))
                                     (stop))))))
          (ok (equal (first outcomes) (format nil "The server did not answer on 127.0.0.1:~a." port))
              "whoever starts it is told")
          (ok (eq (second outcomes) :started) "and it can be started again"))))))

(deftest a-port-already-taken-stops-the-server-before-it-starts
  (let* ((taken (usocket:socket-listen "127.0.0.1" 0))
         (port (usocket:get-local-port taken)))
    (unwind-protect
         (with-env (("KOYA_BASE_URL" "https://cms.example.com") ("KOYA_PORT" (princ-to-string port)))
           (ok (eq (quietly (lambda ()
                              (handler-case (progn (start :db ":memory:") (stop) :started)
                                (usocket:address-in-use-error () :refused))))
                   :refused)
               "whoever starts it is told, not a thread of the server"))
      (usocket:socket-close taken))))

(deftest (a-reload-leaves-the-server-running :marks (:slow))
  (let ((port (free-port)))
    (with-env (("KOYA_BASE_URL" (format nil "http://localhost:~a" port)) ("KOYA_PORT" (princ-to-string port)))
      (let* ((answers '())
             (log (logged (lambda ()
                            (let ((*standard-output* (make-broadcast-stream)))
                              (start :db ":memory:")
                              (unwind-protect
                                   (let ((before *app*))
                                     (reload)
                                     (setf answers (list (status port) (and *app* (not (eq *app* before)))))
                                     (log-info :koya.spec "reloaded"))
                                (stop)))))))
        (ok (equal answers '(200 t)) "it answers from an app built again")
        (ok (< (search "reloaded" log) (search "server stopped" log)) "and was not stopped for it")))))

(deftest (a-reload-that-fails-leaves-the-server-running :marks (:slow))
  (let ((port (free-port)))
    (with-env (("KOYA_BASE_URL" (format nil "http://localhost:~a" port)) ("KOYA_PORT" (princ-to-string port)))
      (sb-int:encapsulate 'ningle-fbr/router::load-system 'broken-file
                          (lambda (load name) (declare (ignore load name)) (error "It does not load")))
      (unwind-protect
           (ok (equal (quietly (lambda ()
                                 (start :db ":memory:")
                                 (unwind-protect
                                      (list (handler-case (progn (reload) :reloaded) (error () :failed))
                                            (status port))
                                   (stop))))
                      '(:failed 200)))
        (sb-int:unencapsulate 'ningle-fbr/router::load-system 'broken-file)))))
