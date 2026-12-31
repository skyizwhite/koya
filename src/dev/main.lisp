(uiop:define-package #:koya-dev
  (:nicknames #:koya-dev/main)
  (:use #:cl)
  (:import-from #:clack)
  (:import-from #:koya-server
                #:check-settings #:db-path #:server-port #:dev-mode #:prepare #:close-store
                #:app #:renew-app #:log-info #:+version+)
  (:import-from #:koya-dev/startup #:check-port-free #:wait-for-answer)
  (:export #:start
           #:stop
           #:reload))
(in-package #:koya-dev)

(defvar *server* nil)

(defun start (&key (server :hunchentoot) (address "127.0.0.1") port (db (db-path)))
  (when *server*
    (restart-case (error "Server is already running.")
      (restart-server () :report "Restart the server" (stop))))
  (check-settings)
  (let ((port (or port (server-port))))
    (check-port-free address port)
    (prepare db)
    (log-info :koya.server "koya ~a starting on ~a:~a" +version+ address port)
    (setf *server* (clack:clackup (lambda (env) (funcall (app) env))
                                  :server server :address address :port port :debug (dev-mode)))
    (unless (wait-for-answer (format nil "http://~a:~a/health" address port))
      (stop)
      (error "The server did not answer on ~a:~a." address port)))
  *server*)

(defun stop ()
  (when *server*
    (clack:stop *server*)
    (setf *server* nil)
    (close-store)
    (log-info :koya.server "server stopped")))

(defun reload ()
  (asdf:load-system :koya-dev)
  (when *server* (prepare (db-path)))
  (renew-app))
