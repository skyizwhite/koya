(defpackage #:koya-server/infra/db/inquiries
  (:use #:cl)
  (:import-from #:koya-server/infra/db/connection #:exec #:fetch #:fetch-one #:col)
  (:import-from #:koya-server/infra/db/sql #:json-path)
  (:import-from #:koya-server/infra/db/contents #:json-column)
  (:import-from #:koya-server/domain/inquiry
                #:make-inquiry #:inquiry-id #:inquiry-space #:inquiry-model #:inquiry-status
                #:inquiry-data #:inquiry-memo #:inquiry-created-at #:inquiry-updated-at)
  (:import-from #:koya-core/json #:parse-json)
  (:import-from #:koya-core/case #:jvalue->data)
  (:import-from #:koya-server/usecases/ports/inquiries #:insert-inquiry #:model-inquiries)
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
                :memo (col row "memo")
                :created-at (col row "created_at") :updated-at (col row "updated_at")))

(defmethod insert-inquiry (inquiry)
  (and (fetch-one "INSERT INTO inquiries (id, space, model, status, data, memo, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                   ON CONFLICT (space, id) DO NOTHING
                   RETURNING id"
                  (inquiry-id inquiry) (inquiry-space inquiry) (inquiry-model inquiry) (inquiry-status inquiry)
                  (json-column (inquiry-data inquiry)) (inquiry-memo inquiry)
                  (inquiry-created-at inquiry) (inquiry-updated-at inquiry))
       t))

(defmethod model-inquiries (space model)
  (mapcar #'row->inquiry
          (fetch "SELECT id, space, model, status, data, memo, created_at, updated_at FROM inquiries
                  WHERE space = ? AND model = ? ORDER BY created_at DESC, id"
                 space model)))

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
