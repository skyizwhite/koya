(uiop:define-package #:koya-server
  (:nicknames #:koya-server/main)
  (:use #:cl)
  (:import-from #:clack)
  (:import-from #:dexador #:http-request-failed)
  (:import-from #:ironclad)
  (:import-from #:koya-server/infra/main
                #:db-path #:server-port #:server-workers #:open-store #:close-store #:write-snapshot #:newer-database
                #:check-settings #:setting-error #:setting-error-problems
                #:load-timezones #:setting-warnings #:dev-mode)
  (:import-from #:koya-server/web/app #:app #:*app* #:install-routes)
  (:import-from #:koya-server/web/lib/assets #:refresh-asset-version)
  (:import-from #:org.shirakumo.verbose)
  (:import-from #:piping #:find-place)
  (:import-from #:usocket #:socket-listen #:socket-close #:connection-refused-error)
  (:import-from #:koya-server/log #:log-info #:log-warn #:log-error)
  (:import-from #:koya-server/version #:+version+)
  (:import-from #:koya-server/cli/commands #:run-operator-command #:backup #:restore #:disable-two-factor #:totp-code)
  (:export #:start
           #:stop
           #:reload
           #:main
           #:save-executable
           #:write-schema-snapshot
           #:totp-code
           #:backup
           #:restore
           #:disable-two-factor
           #:run-command))
(in-package #:koya-server)

(defvar *server* nil)

(defun start-logging ()
  (org.shirakumo.verbose:restart-global-controller)
  (setf (org.shirakumo.verbose:ansi-colors
         (find-place org.shirakumo.verbose:*global-controller* 'org.shirakumo.verbose:repl-faucet))
        nil))

(defun warn-about-settings ()
  (dolist (warning (setting-warnings))
    (log-warn :koya.server "~a" warning)))

(defun check-port-free (address port)
  (socket-close (socket-listen address port :reuse-address t)))

(defun answers-p (address port)
  (handler-case (progn (dexador:get (format nil "http://~a:~a/health" address port)
                                    :keep-alive nil :proxy nil :connect-timeout nil)
                       t)
    (http-request-failed () t)
    (connection-refused-error () nil)))

(defun wait-until-it-answers (address port)
  (unless (loop :repeat 200
                :thereis (answers-p address port)
                :do (sleep 1/20))
    (stop)
    (error "The server did not answer on ~a:~a." address port)))

(defun start (&key (server :hunchentoot) (address "127.0.0.1") port (db (db-path)))
  (when *server*
    (restart-case (error "Server is already running.")
      (restart-server () :report "Restart the server" (stop))))
  (check-settings)
  (let ((port (or port (server-port))))
    (check-port-free address port)
    (load-timezones)
    (open-store db)
    (warn-about-settings)
    (log-info :koya.server "koya ~a starting on ~a:~a" +version+ address port)
    (setf *server* (clack:clackup (app) :server server :address address :port port :debug (dev-mode)))
    (wait-until-it-answers address port))
  *server*)

(defun stop ()
  (when *server*
    (clack:stop *server*)
    (setf *server* nil)
    (close-store)
    (log-info :koya.server "server stopped")))

(defun reload ()
  (stop)
  (asdf:load-system :koya-server)
  (install-routes)
  (setf *app* nil)
  (refresh-asset-version)
  (start))

(defun quit (code)
  (org.shirakumo.verbose:flush)
  (uiop:quit code))

(defun serve ()
  (handler-case (check-settings)
    (setting-error (e)
      (dolist (problem (setting-error-problems e))
        (log-error :koya.server "~a" problem))
      (return-from serve 1)))
  (load-timezones)
  (handler-case (open-store (db-path))
    (newer-database (e)
      (log-error :koya.server "~a" e)
      (return-from serve 1)))
  (warn-about-settings)
  (log-info :koya.server "koya ~a starting on 0.0.0.0:~a with ~a workers" +version+ (server-port) (server-workers))
  (clack:clackup (app) :server :woo :address "0.0.0.0" :port (server-port) :worker-num (server-workers)
                       :debug nil :use-thread nil)
  (close-store)
  (log-info :koya.server "server stopped")
  0)

(defun run-command (arguments)
  (if (null arguments)
      (serve)
      (run-operator-command arguments)))

(defun main ()
  (start-logging)
  (quit (run-command (uiop:command-line-arguments))))

(defun stop-logging ()
  (let ((thread (and org.shirakumo.verbose:*global-controller*
                     (org.shirakumo.verbose:thread org.shirakumo.verbose:*global-controller*))))
    (org.shirakumo.verbose:remove-global-controller)
    (when thread
      (sb-thread:join-thread thread :default nil))))

(defun add-woo-handler-nickname ()
  (let ((nicknames (package-nicknames :woo)))
    (unless (member "CLACK/HANDLER/WOO" nicknames :test #'string=)
      (rename-package :woo :woo (cons "CLACK/HANDLER/WOO" nicknames)))))

(defun save-executable (path)
  (setf ironclad::*os-prng-stream* nil)
  (stop-logging)
  (add-woo-handler-nickname)
  (sb-ext:save-lisp-and-die path :executable t :toplevel #'main
                                 :save-runtime-options t))

(defun write-schema-snapshot ()
  (write-snapshot))
