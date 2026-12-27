(defpackage #:koya-server/web/ui/select-filters
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema #:model-fields #:field-name #:field-type #:field-option #:name-key)
  (:import-from #:koya-server/web/lib/http #:param)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:read-selected
           #:selected-query
           #:~select-filters))
(in-package #:koya-server/web/ui/select-filters)

(defun select-fields (model)
  (remove :select (model-fields model) :key #'field-type :test-not #'eq))

(defun filter-key (name)
  (intern (format nil "F-~a" (symbol-name (name-key name))) :keyword))

(defun filter-param (field)
  (string-downcase (symbol-name (filter-key (field-name field)))))

(defun read-selected (params model)
  (loop :for field :in (select-fields model)
        :for value := (param params (filter-param field))
        :when (member value (field-option field :options) :test #'equal)
          :collect (cons (field-name field) value)))

(defun selected-query (selected)
  (loop :for (name . value) :in selected :append (list (filter-key name) value)))

(defcomp ~select-filters (&key model selected)
  (hsx
   (<> (loop :for field :in (select-fields model)
             :for id := (filter-param field)
             :for chosen := (cdr (assoc (field-name field) selected :test #'equal))
             :collect (hsx (span :class "flex items-center gap-2"
                             (label :for id :class "text-sm text-muted" (field-name field))
                             (select :id id :name id :class "text-sm"
                               (option :value "" :selected (null chosen) (say "All"))
                               (loop :for option :in (field-option field :options)
                                     :collect (hsx (option :value option :selected (equal option chosen) option))))))))))
