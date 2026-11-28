(defpackage #:koya-server/domain/references
  (:use #:cl)
  (:import-from #:koya-core/data #:array-p)
  (:import-from #:koya-core/schema
                #:schema-models #:schema-model #:model-name #:model-fields #:field-type #:field-option
                #:field-fields #:field-row-kinds #:custom-field-name #:custom-field-fields #:field-value #:row-kind
                #:map-data-fields)
  (:import-from #:koya-server/domain/media #:media-id #:media-space #:media-path #:media-path-prefix)
  (:import-from #:cl-ppcre #:create-scanner #:quote-meta-chars #:regex-replace-all)
  (:import-from #:koya-server/domain/content
                #:content-model #:content-published #:content-draft #:content-published-p #:content-draft-p
                #:content-id #:content-label)
  (:export #:reference-fields
           #:referrers
           #:refers-p
           #:media-fields
           #:mentioned-ids
           #:media-mover))
(in-package #:koya-server/domain/references)

(defun matching (fields predicate)
  (loop :for field :in fields
        :for inner := (case (field-type field)
                        (:custom (matching (field-fields field) predicate))
                        (:repeater (loop :for kind :in (field-row-kinds field)
                                         :for entries := (matching (custom-field-fields kind) predicate)
                                         :when entries :collect (cons (custom-field-name kind) entries))))
        :when (or inner (funcall predicate field))
          :collect (cons field inner)))

(defun some-inside (test field inner value)
  (if (eq (field-type field) :repeater)
      (and (array-p value)
           (some (lambda (row)
                   (let* ((kind (row-kind field row))
                          (entries (and kind (cdr (assoc (custom-field-name kind) inner :test #'equal)))))
                     (and entries (funcall test entries row))))
                 value))
      (funcall test inner value)))

(defun fields-by-model (schema predicate)
  (let ((table (make-hash-table :test 'equal)))
    (dolist (model (and schema (schema-models schema)) table)
      (let ((fields (matching (model-fields model) predicate)))
        (when fields (setf (gethash (model-name model) table) fields))))))

(defun reference-fields (schema target)
  (fields-by-model schema (lambda (f) (and (eq (field-type f) :reference)
                                           (equal (field-option f :model) target)))))

(defun media-fields (schema)
  (fields-by-model schema (lambda (f) (member (field-type f) '(:media :richtext)))))

(defun data-refers-p (fields data id)
  (and (listp data)
       (some (lambda (entry)
               (destructuring-bind (field . inner) entry
                 (let ((value (field-value data field)))
                   (if inner
                       (some-inside (lambda (entries v) (data-refers-p entries v id)) field inner value)
                       (typecase value
                         (string (string= value id))
                         (vector (find id value :test #'equal)))))))
             fields)))

(defun refers-p (content fields id)
  (let ((fields (gethash (content-model content) fields)))
    (and fields
         (or (and (content-published-p content) (data-refers-p fields (content-published content) id))
             (and (content-draft-p content) (data-refers-p fields (content-draft content) id)))
         t)))

(defun mentions-p (fields data id)
  (and (listp data)
       (some (lambda (entry)
               (destructuring-bind (field . inner) entry
                 (let ((value (field-value data field)))
                   (if inner
                       (some-inside (lambda (entries v) (mentions-p entries v id)) field inner value)
                       (typecase value
                         (string (if (eq (field-type field) :media) (string= value id) (search id value)))
                         (vector (and (eq (field-type field) :media) (find id value :test #'equal) t)))))))
             fields)))

(defun data-mentioned-ids (fields data ids)
  (remove-if-not (lambda (id) (mentions-p fields data id)) ids))

(defun mentioned-ids (content fields ids)
  (let ((fields (gethash (content-model content) fields)))
    (and fields
         (union (and (content-published-p content) (data-mentioned-ids fields (content-published content) ids))
                (and (content-draft-p content) (data-mentioned-ids fields (content-draft content) ids))
                :test #'string=))))

(defun referrers (schema contents)
  (sort (mapcar (lambda (content)
                  (let ((model (schema-model schema (content-model content))))
                    (list :model model :id (content-id content) :label (content-label content model))))
                contents)
        (lambda (a b)
          (let ((ma (model-name (getf a :model))) (mb (model-name (getf b :model))))
            (or (string< ma mb)
                (and (string= ma mb) (string-lessp (getf a :label) (getf b :label))))))))

(defun media-mover (moves)
  (let ((ids (make-hash-table :test 'equal))
        (paths (make-hash-table :test 'equal)))
    (loop :for (old . new) :in moves
          :do (setf (gethash (media-id old) ids) (media-id new)
                    (gethash (media-path old) paths) (media-path new)))
    (let ((scanner (and moves (create-scanner
                               (format nil "~a[0-9A-Za-z]+\\.[a-z]+"
                                       (quote-meta-chars (media-path-prefix (media-space (car (first moves))))))))))
      (flet ((moved-id (id) (if (stringp id) (gethash id ids id) id))
             (moved-paths (html)
               (if scanner
                   (regex-replace-all scanner html (lambda (path) (gethash path paths path)) :simple-calls t)
                   html)))
        (lambda (model data)
          (map-data-fields (model-fields model) data
                           (lambda (field value found object outer)
                             (declare (ignore outer))
                             (when found
                               (case (field-type field)
                                 (:media (setf (field-value object field)
                                               (if (array-p value) (map 'vector #'moved-id value) (moved-id value))))
                                 (:richtext (when (stringp value)
                                              (setf (field-value object field) (moved-paths value))))))
                             object)))))))
