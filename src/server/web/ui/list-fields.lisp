(defpackage #:koya-server/web/ui/list-fields
  (:use #:cl)
  (:import-from #:koya-core/schema #:model-fields #:model-field #:model-label)
  (:export #:list-fields))
(in-package #:koya-server/web/ui/list-fields)

(defun list-fields (model)
  (let ((label (and (model-label model) (model-field model (model-label model))))
        (fields (model-fields model)))
    (if label
        (cons label (remove label fields))
        fields)))
