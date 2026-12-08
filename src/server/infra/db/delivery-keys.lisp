(defpackage #:koya-server/infra/db/delivery-keys
  (:use #:cl)
  (:import-from #:koya-server/infra/db/connection #:fetch #:fetch-one #:fetch-value #:col)
  (:import-from #:koya-server/domain/key #:make-key #:key-id #:key-hash #:key-label #:key-created-at)
  (:import-from #:koya-server/usecases/ports/keys
                #:insert-delivery-key #:stored-delivery-keys
                #:list-delivery-keys #:delete-delivery-key #:space-by-delivery-key-hash))
(in-package #:koya-server/infra/db/delivery-keys)

(defmethod insert-delivery-key (space key)
  (and (fetch-one "INSERT INTO delivery_keys (id, space, key_hash, label, created_at) VALUES (?, ?, ?, ?, ?)
                   ON CONFLICT (id) DO NOTHING
                   ON CONFLICT (key_hash) DO NOTHING
                   RETURNING id"
                  (key-id key) space (key-hash key) (key-label key) (key-created-at key))
       t))

(defmethod list-delivery-keys (space)
  (mapcar (lambda (row) (make-key :id (col row "id") :label (col row "label") :created-at (col row "created_at")))
          (fetch "SELECT id, label, created_at FROM delivery_keys WHERE space = ? ORDER BY created_at" space)))

(defmethod delete-delivery-key (space id)
  (and (fetch-one "DELETE FROM delivery_keys WHERE space = ? AND id = ? RETURNING id" space id) t))

(defmethod space-by-delivery-key-hash (hash)
  (fetch-value "SELECT space FROM delivery_keys WHERE key_hash = ?" hash))

(defmethod stored-delivery-keys (space)
  (mapcar (lambda (row) (make-key :id (col row "id") :hash (col row "key_hash")
                                  :label (col row "label") :created-at (col row "created_at")))
          (fetch "SELECT * FROM delivery_keys WHERE space = ? ORDER BY created_at" space)))
