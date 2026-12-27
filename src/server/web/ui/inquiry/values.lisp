(defpackage #:koya-server/web/ui/inquiry/values
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema #:model-kind #:field-type #:field-value #:model-statuses #:status-name #:status-archived-p)
  (:import-from #:koya-server/web/lib/value-text #:value-text)
  (:import-from #:koya-server/web/lib/target #:target-model)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:inquiry-value-text
           #:~status-options
           #:target-inquiry-model))
(in-package #:koya-server/web/ui/inquiry/values)

(defun inquiry-value-text (field data)
  (multiple-value-bind (value found) (field-value data field)
    (if (eq (field-type field) :boolean)
        (value-text field (and found (not (eq value :null)) value) t nil)
        (value-text field value found nil))))

(defcomp ~status-options (&key model selected)
  (hsx
   (<> (loop :for status :in (model-statuses model)
             :for name := (status-name status)
             :collect (hsx (option :value name :selected (equal name selected)
                             (if (status-archived-p status) (say "~a (archived)" name) name)))))))

(defun target-inquiry-model (params)
  (let ((model (target-model params)))
    (and model (eq (model-kind model) :inquiry) model)))
