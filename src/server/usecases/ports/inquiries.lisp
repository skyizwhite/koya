(defpackage #:koya-server/usecases/ports/inquiries
  (:use #:cl)
  (:export #:insert-inquiry
           #:model-inquiries
           #:map-space-inquiries
           #:list-inquiries
           #:count-inquiries
           #:find-inquiry
           #:update-inquiry
           #:delete-inquiry))
(in-package #:koya-server/usecases/ports/inquiries)

(defgeneric insert-inquiry (inquiry))

(defgeneric model-inquiries (space model))

(defgeneric map-space-inquiries (space function))

(defgeneric list-inquiries (space model schema-model &key statuses filters search limit offset))

(defgeneric count-inquiries (space model &key statuses))

(defgeneric find-inquiry (space model id))

(defgeneric update-inquiry (inquiry))

(defgeneric delete-inquiry (space model id))
