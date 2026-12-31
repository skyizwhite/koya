(uiop:define-package #:koya-server
  (:nicknames #:koya-server/main)
  (:use #:cl)
  (:import-from #:clack)
  (:import-from #:ironclad)
  (:import-from #:koya-server/infra/main
                #:db-path #:server-port #:server-workers #:open-store #:close-store #:write-snapshot #:newer-database
                #:check-settings #:setting-error #:setting-error-problems
                #:load-timezones #:setting-warnings #:dev-mode)
  (:import-from #:koya-server/web/app #:app #:*app* #:build-app #:install-routes)
  (:import-from #:koya-server/web/lib/assets #:refresh-asset-version)
  (:import-from #:org.shirakumo.verbose)
  (:import-from #:piping #:find-place)
  (:import-from #:koya-server/log #:log-info #:log-warn #:log-error)
  (:import-from #:koya-server/version #:+version+)
  (:import-from #:koya-server/cli/commands #:run-operator-command #:backup #:restore #:disable-two-factor #:totp-code)
  (:export #:check-settings
           #:db-path
           #:server-port
           #:dev-mode
           #:prepare
           #:close-store
           #:app
           #:renew-app
           #:log-info
           #:+version+
           #:main
           #:save-executable
           #:write-schema-snapshot
           #:totp-code
           #:backup
           #:restore
           #:disable-two-factor
           #:run-command))
(in-package #:koya-server)

(defun warn-about-settings ()
  (dolist (warning (setting-warnings))
    (log-warn :koya.server "~a" warning)))

(defun prepare (db)
  (load-timezones)
  (open-store db)
  (warn-about-settings))

(defun serve ()
  (handler-case (check-settings)
    (setting-error (e)
      (dolist (problem (setting-error-problems e))
        (log-error :koya.server "~a" problem))
      (return-from serve 1)))
  (handler-case (prepare (db-path))
    (newer-database (e)
      (log-error :koya.server "~a" e)
      (return-from serve 1)))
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

(defun start-logging ()
  (org.shirakumo.verbose:restart-global-controller)
  (setf (org.shirakumo.verbose:ansi-colors
         (find-place org.shirakumo.verbose:*global-controller* 'org.shirakumo.verbose:repl-faucet))
        nil))

(defun quit (code)
  (org.shirakumo.verbose:flush)
  (uiop:quit code))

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

(defun renew-app ()
  (install-routes)
  (setf *app* (build-app))
  (refresh-asset-version))

(defun write-schema-snapshot ()
  (write-snapshot))
