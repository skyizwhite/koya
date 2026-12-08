(defpackage #:koya-server/usecases/ports/backups
  (:use #:cl)
  (:export #:backup-instance
           #:restore-instance))
(in-package #:koya-server/usecases/ports/backups)

(defgeneric backup-instance (directory))

(defgeneric restore-instance (directory))
