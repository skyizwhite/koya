(defpackage #:koya-server/version
  (:use #:cl)
  (:export #:+version+ #:+repository+))
(in-package #:koya-server/version)

(defparameter +version+ (asdf:component-version (asdf:find-system "koya-server")))

(defparameter +repository+ (asdf:system-homepage (asdf:find-system "koya-server")))
