(defpackage #:koya-server/infra/db/inquiry-keys
  (:use #:cl)
  (:import-from #:koya-server/infra/db/connection #:fetch #:fetch-one #:fetch-value #:col)
  (:import-from #:koya-server/domain/key #:make-key #:key-id #:key-hash #:key-label #:key-created-at)
  (:import-from #:koya-server/usecases/ports/keys
                #:insert-inquiry-key #:list-inquiry-keys #:delete-inquiry-key #:space-by-inquiry-key-hash
                #:stored-inquiry-keys))
(in-package #:koya-server/infra/db/inquiry-keys)

(defmethod insert-inquiry-key (space key)
  (and (fetch-one "INSERT INTO inquiry_keys (id, space, key_hash, label, created_at) VALUES (?, ?, ?, ?, ?)
                   ON CONFLICT (id) DO NOTHING
                   ON CONFLICT (key_hash) DO NOTHING
                   RETURNING id"
                  (key-id key) space (key-hash key) (key-label key) (key-created-at key))
       t))

(defmethod list-inquiry-keys (space)
  (mapcar (lambda (row) (make-key :id (col row "id") :label (col row "label") :created-at (col row "created_at")))
          (fetch "SELECT id, label, created_at FROM inquiry_keys WHERE space = ? ORDER BY created_at" space)))

(defmethod stored-inquiry-keys (space)
  (mapcar (lambda (row) (make-key :id (col row "id") :hash (col row "key_hash")
                                  :label (col row "label") :created-at (col row "created_at")))
          (fetch "SELECT * FROM inquiry_keys WHERE space = ? ORDER BY created_at" space)))

(defmethod delete-inquiry-key (space id)
  (and (fetch-one "DELETE FROM inquiry_keys WHERE space = ? AND id = ? RETURNING id" space id) t))

(defmethod space-by-inquiry-key-hash (hash)
  (fetch-value "SELECT space FROM inquiry_keys WHERE key_hash = ?" hash))
