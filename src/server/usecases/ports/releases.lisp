(defpackage #:koya-server/usecases/ports/releases
  (:use #:cl)
  (:export #:latest-release))
(in-package #:koya-server/usecases/ports/releases)

(defgeneric latest-release (repository))
