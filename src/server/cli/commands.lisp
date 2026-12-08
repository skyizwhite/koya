(defpackage #:koya-server/cli/commands
  (:use #:cl)
  (:import-from #:koya-server/usecases/backups #:backup #:restore)
  (:import-from #:koya-server/usecases/settings #:totp-code)
  (:import-from #:koya-server/log #:log-info #:log-error)
  (:import-from #:koya-server/version #:+version+)
  (:export #:run-operator-command
           #:backup
           #:restore
           #:totp-code))
(in-package #:koya-server/cli/commands)

(defun run-operator-command (arguments)
  (destructuring-bind (&optional command directory &rest more) arguments
    (cond ((and (equal command "--version") (null directory))
           (format t "koya ~a~%" +version+)
           0)
          ((and (member command '("backup" "restore") :test #'equal) directory (null more))
           (handler-case
               (progn
                 (if (equal command "backup")
                     (log-info :koya.backup "backed up to ~a" (backup directory))
                     (log-info :koya.backup "restored from ~a" (restore directory)))
                 0)
             (error (e)
               (log-error :koya.backup "~a" e)
               1)))
          (t (log-error :koya.server "usage: koya, koya --version, koya backup <directory> or koya restore <directory>")
             2))))
