(defpackage #:koya-server/usecases/backups
  (:use #:cl)
  (:import-from #:koya-server/usecases/ports/backups #:backup-instance #:restore-instance)
  (:export #:backup
           #:restore))
(in-package #:koya-server/usecases/backups)

(defun backup (directory)
  (backup-instance directory))

(defun restore (directory)
  (restore-instance directory))
