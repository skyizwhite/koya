(defpackage #:koya-server/infra/db/content-revisions
  (:use #:cl)
  (:import-from #:koya-server/infra/db/connection #:exec #:fetch #:fetch-one #:fetch-value #:col)
  (:import-from #:koya-server/infra/db/sql #:sql #:bound #:fragment #:all-of)
  (:import-from #:koya-server/domain/revision
                #:make-revision #:revision-content-id #:revision-event #:revision-data #:revision-by
                #:revision-created-at)
  (:import-from #:koya-core/json
                #:parse-json #:to-json)
  (:import-from #:koya-core/case
                #:jvalue->data #:data->jobject)
  (:import-from #:koya-server/usecases/ports/contents
                #:record-revision #:delete-revisions #:list-revisions #:count-revisions #:find-revision
                #:content-history))
(in-package #:koya-server/infra/db/content-revisions)

(defun row->revision (row)
  (make-revision :id (col row "id")
                 :content-id (col row "content_id")
                 :event (col row "event")
                 :data (jvalue->data (parse-json (col row "data")) :intern t)
                 :by (col row "written_by")
                 :created-at (col row "created_at")))

(defmethod record-revision (space revision)
  (exec "INSERT INTO content_revisions (space, content_id, event, data, written_by, created_at) VALUES (?, ?, ?, ?, ?, ?)"
        space (revision-content-id revision) (revision-event revision) (to-json (data->jobject (revision-data revision)))
        (revision-by revision) (revision-created-at revision)))

(defmethod delete-revisions (space content-id)
  (exec "DELETE FROM content_revisions WHERE space = ? AND content_id = ?" space content-id))

(defun revisions-where (space content-id published-only)
  (all-of (list (sql "space = ? AND content_id = ?" space content-id)
                (and published-only (sql "event = 'publish'")))))

(defmethod list-revisions (space content-id &key published-only (limit 20) (offset 0))
  (mapcar #'row->revision
          (fetch (fragment "SELECT * FROM content_revisions WHERE ~a ORDER BY id DESC LIMIT ~a OFFSET ~a"
                           (revisions-where space content-id published-only) (bound limit) (bound offset)))))

(defmethod count-revisions (space content-id &key published-only)
  (fetch-value (fragment "SELECT COUNT(*) FROM content_revisions WHERE ~a"
                         (revisions-where space content-id published-only))))

(defmethod find-revision (space content-id id)
  (let ((row (fetch-one "SELECT * FROM content_revisions WHERE space = ? AND content_id = ? AND id = ?"
                        space content-id id)))
    (and row (row->revision row))))

(defmethod content-history (space content-id)
  (mapcar #'row->revision
          (fetch "SELECT * FROM content_revisions WHERE space = ? AND content_id = ? ORDER BY id" space content-id)))
