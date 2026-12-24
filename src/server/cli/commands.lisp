(defpackage #:koya-server/cli/commands
  (:use #:cl)
  (:import-from #:koya-server/usecases/auth #:disable-two-factor)
  (:import-from #:koya-server/usecases/backups #:backup #:restore)
  (:import-from #:koya-server/usecases/settings #:totp-code)
  (:import-from #:koya-server/log #:log-info #:log-error)
  (:import-from #:koya-server/version #:+version+)
  (:export #:run-operator-command
           #:backup
           #:restore
           #:disable-two-factor
           #:totp-code))
(in-package #:koya-server/cli/commands)

(defun run-logged (category thunk)
  (handler-case (progn (log-info category "~a" (funcall thunk)) 0)
    (error (e)
      (log-error category "~a" e)
      1)))

(defun run-operator-command (arguments)
  (destructuring-bind (&optional command directory &rest more) arguments
    (cond ((and (equal command "--version") (null directory))
           (format t "koya ~a~%" +version+)
           0)
          ((and (equal command "backup") directory (null more))
           (run-logged :koya.backup (lambda () (format nil "backed up to ~a" (backup directory)))))
          ((and (equal command "restore") directory (null more))
           (run-logged :koya.backup (lambda () (format nil "restored from ~a" (restore directory)))))
          ((and (equal command "disable-two-factor") (null directory))
           (run-logged :koya.auth (lambda ()
                                    (if (disable-two-factor)
                                        "two-factor login is turned off"
                                        "two-factor login was already off"))))
          (t (log-error :koya.server "usage: koya, koya --version, koya backup <directory>, koya restore <directory> or koya disable-two-factor")
             2))))
