(defpackage #:koya-server/domain/inquiry
  (:use #:cl)
  (:import-from #:koya-server/domain/lib/label #:data-label)
  (:export #:inquiry #:make-inquiry
           #:inquiry-id #:inquiry-space #:inquiry-model #:inquiry-status
           #:inquiry-data #:inquiry-created-at #:inquiry-updated-at
           #:inquiry-label))
(in-package #:koya-server/domain/inquiry)

(defstruct inquiry
  id space model status data created-at updated-at)

(defun inquiry-label (inquiry model)
  (data-label model (inquiry-data inquiry) (inquiry-id inquiry)))
