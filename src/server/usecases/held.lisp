(defpackage #:koya-server/usecases/held
  (:use #:cl)
  (:import-from #:koya-core/schema #:model-fields #:field-type #:field-option #:map-data-fields)
  (:import-from #:koya-core/data #:array-p)
  (:import-from #:koya-server/usecases/ports/contents #:find-contents-by-ids)
  (:import-from #:koya-server/domain/content #:content-labels #:held-ids #:content-published-p)
  (:import-from #:koya-server/domain/media #:media-filename)
  (:import-from #:koya-server/usecases/ports/media #:find-media-by-ids)
  (:import-from #:koya-server/usecases/ports/spaces #:find-model)
  (:export #:read-held
           #:read-media
           #:read-contents
           #:read-referenced
           #:usable-id-p
           #:held-names
           #:held-entry))
(in-package #:koya-server/usecases/held)

(defun held-in (fields datas)
  (let ((media '())
        (references (make-hash-table :test 'equal)))
    (dolist (data datas)
      (map-data-fields fields data
                       (lambda (field value found object outer)
                         (declare (ignore found outer))
                         (when (member (field-type field) '(:media :reference))
                           (let ((ids (held-ids value (array-p value))))
                             (if (eq (field-type field) :media)
                                 (setf media (append ids media))
                                 (when ids
                                   (let ((target (field-option field :model)))
                                     (setf (gethash target references) (append ids (gethash target references))))))))
                         object)))
    (values media references)))

(defun read-media (space ids)
  (if ids (find-media-by-ids space ids) (make-hash-table :test 'equal)))

(defun read-contents (space target ids)
  (if ids (find-contents-by-ids space target ids) (make-hash-table :test 'equal)))

(defun read-referenced (space references)
  (let ((contents (make-hash-table :test 'equal)))
    (maphash (lambda (target ids) (setf (gethash target contents) (read-contents space target ids)))
             references)
    contents))

(defun read-held (space model datas &key (fields (model-fields model)))
  (multiple-value-bind (media references) (held-in fields datas)
    (values (read-media space media)
            (read-referenced space references))))

(defun held-names (space model datas &key (fields (model-fields model)))
  (multiple-value-bind (media contents) (read-held space model datas :fields fields)
    (let ((media-names (make-hash-table :test 'equal))
          (content-names (make-hash-table :test 'equal)))
      (maphash (lambda (id media) (setf (gethash id media-names) (media-filename media))) media)
      (maphash (lambda (target found)
                 (setf (gethash target content-names) (content-labels found (find-model space target))))
               contents)
      (values media-names content-names))))

(defun held-entry (media contents field id)
  (let ((table (if (eq (field-type field) :media)
                   media
                   (gethash (field-option field :model) contents))))
    (and table (gethash id table))))

(defun usable-id-p (media contents field id)
  (let ((entry (held-entry media contents field id)))
    (and entry
         (or (eq (field-type field) :media) (content-published-p entry))
         t)))
