(defpackage #:koya-server/domain/lib/label
  (:use #:cl)
  (:import-from #:koya-core/schema #:model-label #:model-field #:field-value)
  (:export #:data-label))
(in-package #:koya-server/domain/lib/label)

(defun data-label (model data id)
  (let* ((label (model-label model))
         (field (and label (model-field model label)))
         (value (and field (field-value data field))))
    (if (and (stringp value) (plusp (length value)))
        value
        id)))
