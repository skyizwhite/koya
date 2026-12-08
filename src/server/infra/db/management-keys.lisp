(defpackage #:koya-server/infra/db/management-keys
  (:use #:cl)
  (:import-from #:koya-server/infra/db/connection #:fetch #:fetch-one #:fetch-value #:col)
  (:import-from #:koya-server/domain/key #:make-key #:key-id #:key-hash #:key-label #:key-created-at)
  (:import-from #:koya-server/usecases/ports/keys
                #:insert-management-key #:stored-management-keys
                #:label-by-management-key-hash #:list-management-keys #:delete-management-key
                #:space-by-management-key-hash))
(in-package #:koya-server/infra/db/management-keys)

(defmethod insert-management-key (space key)
  (and (fetch-one "INSERT INTO management_keys (id, space, key_hash, label, created_at) VALUES (?, ?, ?, ?, ?)
                   ON CONFLICT (id) DO NOTHING
                   ON CONFLICT (key_hash) DO NOTHING
                   RETURNING id"
                  (key-id key) space (key-hash key) (key-label key) (key-created-at key))
       t))

(defmethod list-management-keys (space)
  (mapcar (lambda (row) (make-key :id (col row "id") :label (col row "label") :created-at (col row "created_at")))
          (fetch "SELECT id, label, created_at FROM management_keys WHERE space = ? ORDER BY created_at" space)))

(defmethod delete-management-key (space id)
  (and (fetch-one "DELETE FROM management_keys WHERE space = ? AND id = ? RETURNING id" space id) t))

(defmethod label-by-management-key-hash (hash)
  (fetch-value "SELECT label FROM management_keys WHERE key_hash = ?" hash))

(defmethod space-by-management-key-hash (hash)
  (fetch-value "SELECT space FROM management_keys WHERE key_hash = ?" hash))

(defmethod stored-management-keys (space)
  (mapcar (lambda (row) (make-key :id (col row "id") :hash (col row "key_hash")
                                  :label (col row "label") :created-at (col row "created_at")))
          (fetch "SELECT * FROM management_keys WHERE space = ? ORDER BY created_at" space)))
