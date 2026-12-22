(defpackage #:koya-server/domain/inquiry
  (:use #:cl)
  (:import-from #:koya-core/schema #:model-label #:model-field #:field-value)
  (:export #:inquiry #:make-inquiry
           #:inquiry-id #:inquiry-space #:inquiry-model #:inquiry-status
           #:inquiry-data #:inquiry-memo #:inquiry-created-at #:inquiry-updated-at
           #:inquiry-label))
(in-package #:koya-server/domain/inquiry)

(defstruct inquiry
  id space model status data (memo "") created-at updated-at)

(defun inquiry-label (inquiry model)
  (let* ((label (model-label model))
         (field (and label (model-field model label)))
         (value (and field (field-value (inquiry-data inquiry) field))))
    (if (and (stringp value) (plusp (length value)))
        value
        (inquiry-id inquiry))))
