(defpackage #:koya-server/infra/db/inquiries
  (:use #:cl)
  (:import-from #:koya-server/infra/db/connection #:exec #:fetch #:fetch-one #:fetch-value #:col)
  (:import-from #:koya-server/infra/db/sql
                #:json-path #:sql #:bound #:fragment #:all-of #:any-of #:in-list #:like-pattern)
  (:import-from #:koya-server/infra/db/content-query #:build-where)
  (:import-from #:koya-server/domain/query #:search-filters)
  (:import-from #:koya-server/infra/db/contents #:json-column)
  (:import-from #:koya-server/domain/inquiry
                #:make-inquiry #:inquiry-id #:inquiry-space #:inquiry-model #:inquiry-status
                #:inquiry-data #:inquiry-created-at #:inquiry-updated-at)
  (:import-from #:koya-core/json #:parse-json)
  (:import-from #:koya-core/case #:jvalue->data)
  (:import-from #:koya-server/usecases/ports/inquiries
                #:insert-inquiry #:model-inquiries #:map-space-inquiries #:list-inquiries #:count-inquiries
                #:find-inquiry #:update-inquiry #:delete-inquiry)
  (:export #:rename-inquiry-models
           #:rename-inquiry-field
           #:drop-inquiry-field
           #:drop-model-inquiries
           #:rename-inquiry-status))
(in-package #:koya-server/infra/db/inquiries)

(defun row->inquiry (row)
  (make-inquiry :id (col row "id") :space (col row "space") :model (col row "model")
                :status (col row "status")
                :data (jvalue->data (parse-json (col row "data")) :intern t)
                :created-at (col row "created_at") :updated-at (col row "updated_at")))

(defmethod insert-inquiry (inquiry)
  (and (fetch-one "INSERT INTO inquiries (id, space, model, status, data, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?)
                   ON CONFLICT (space, id) DO NOTHING
                   RETURNING id"
                  (inquiry-id inquiry) (inquiry-space inquiry) (inquiry-model inquiry) (inquiry-status inquiry)
                  (json-column (inquiry-data inquiry))
                  (inquiry-created-at inquiry) (inquiry-updated-at inquiry))
       t))

(defparameter +columns+ (sql "id, space, model, status, data, created_at, updated_at"))

(defmethod model-inquiries (space model)
  (mapcar #'row->inquiry
          (fetch (fragment "SELECT ~a FROM inquiries WHERE space = ~a AND model = ~a ORDER BY created_at DESC, rowid DESC"
                           +columns+ (bound space) (bound model)))))

(defmethod map-space-inquiries (space function)
  (dolist (id (mapcar (lambda (row) (col row "id"))
                      (fetch "SELECT id FROM inquiries WHERE space = ? ORDER BY created_at, rowid" space)))
    (let ((row (fetch-one (fragment "SELECT ~a FROM inquiries WHERE space = ~a AND id = ~a"
                                    +columns+ (bound space) (bound id)))))
      (when row (funcall function (row->inquiry row))))))

(defun search-sql (schema-model search)
  (build-where nil schema-model (sql "data") :and (search-filters schema-model search)))

(defmethod list-inquiries (space model schema-model &key statuses search limit (offset 0))
  (let* ((where (all-of (list (sql "space = ? AND model = ?" space model)
                              (fragment "status IN ~a" (in-list statuses))
                              (and search (search-sql schema-model search)))))
         (total (fetch-value (fragment "SELECT COUNT(*) FROM inquiries WHERE ~a" where)))
         (rows (fetch (fragment "SELECT ~a FROM inquiries WHERE ~a ORDER BY created_at DESC, rowid DESC LIMIT ~a OFFSET ~a"
                                +columns+ where (bound (or limit -1)) (bound offset)))))
    (values (mapcar #'row->inquiry rows) total)))

(defmethod count-inquiries (space model &key statuses)
  (fetch-value (fragment "SELECT COUNT(*) FROM inquiries WHERE ~a"
                         (all-of (list (sql "space = ? AND model = ?" space model)
                                       (and statuses (fragment "status IN ~a" (in-list statuses))))))))

(defmethod find-inquiry (space model id)
  (let ((row (fetch-one (fragment "SELECT ~a FROM inquiries WHERE space = ~a AND model = ~a AND id = ~a"
                                  +columns+ (bound space) (bound model) (bound id)))))
    (and row (row->inquiry row))))

(defmethod update-inquiry (inquiry)
  (and (fetch-one "UPDATE inquiries SET status = ?, data = ?, updated_at = ?
                   WHERE space = ? AND model = ? AND id = ? RETURNING id"
                  (inquiry-status inquiry) (json-column (inquiry-data inquiry)) (inquiry-updated-at inquiry)
                  (inquiry-space inquiry) (inquiry-model inquiry) (inquiry-id inquiry))
       t))

(defmethod delete-inquiry (space model id)
  (and (fetch-one "DELETE FROM inquiries WHERE space = ? AND model = ? AND id = ? RETURNING id" space model id)
       t))

(defun rename-inquiry-models (space from to)
  (exec "UPDATE inquiries SET model = ? WHERE space = ? AND model = ?" to space from))

(defun rename-inquiry-field (space model from to)
  (let ((old (json-path from)))
    (exec "UPDATE inquiries SET data = json_set(json_remove(data, ?), ?, json_extract(data, ?))
           WHERE space = ? AND model = ? AND json_type(data, ?) IS NOT NULL"
          old (json-path to) old space model old)))

(defun drop-inquiry-field (space model field)
  (exec "UPDATE inquiries SET data = json_remove(data, ?) WHERE space = ? AND model = ?"
        (json-path field) space model))

(defun drop-model-inquiries (space model)
  (exec "DELETE FROM inquiries WHERE space = ? AND model = ?" space model))

(defun rename-inquiry-status (space model from to)
  (exec "UPDATE inquiries SET status = ? WHERE space = ? AND model = ? AND status = ?" to space model from))
