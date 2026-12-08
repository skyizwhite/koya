(defpackage #:koya-server/version
  (:use #:cl)
  (:export #:+version+))
(in-package #:koya-server/version)

(defparameter +version+ (asdf:component-version (asdf:find-system "koya-server")))
