(defpackage #:koya-server/usecases/ports/backups
  (:use #:cl)
  (:export #:backup
           #:restore))
(in-package #:koya-server/usecases/ports/backups)

(defgeneric backup (directory))

(defgeneric restore (directory))
