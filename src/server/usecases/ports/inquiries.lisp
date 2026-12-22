(defpackage #:koya-server/usecases/ports/inquiries
  (:use #:cl)
  (:export #:insert-inquiry
           #:model-inquiries))
(in-package #:koya-server/usecases/ports/inquiries)

(defgeneric insert-inquiry (inquiry))

(defgeneric model-inquiries (space model))
