(defpackage #:koya-server/usecases/keys
  (:use #:cl)
  (:import-from #:koya-core/ulid
                #:make-ulid)
  (:import-from #:koya-server/domain/key
                #:make-key #:new-delivery-key #:new-management-key #:new-inquiry-key #:hash-key #:new-webhook-secret)
  (:import-from #:koya-core/text #:text)
  (:import-from #:koya-server/domain/errors #:fail #:not-found)
  (:import-from #:koya-server/usecases/ports/keys
                #:insert-delivery-key #:list-delivery-keys #:delete-delivery-key
                #:space-by-delivery-key-hash
                #:insert-management-key #:list-management-keys #:delete-management-key
                #:space-by-management-key-hash #:label-by-management-key-hash
                #:insert-inquiry-key #:list-inquiry-keys #:delete-inquiry-key #:space-by-inquiry-key-hash)
  (:import-from #:koya-server/usecases/ports/spaces
                #:space-webhook-secret #:set-webhook-secret)
  (:export #:create-delivery-key
           #:list-delivery-keys
           #:remove-delivery-key
           #:space-for-delivery-key
           #:create-management-key
           #:list-management-keys
           #:remove-management-key
           #:space-for-management-key
           #:management-key-label
           #:create-inquiry-key
           #:list-inquiry-keys
           #:remove-inquiry-key
           #:space-for-inquiry-key
           #:space-webhook-secret
           #:rotate-webhook-secret))
(in-package #:koya-server/usecases/keys)

(defun create-key (space label new-key insert)
  (loop (let ((key (funcall new-key))
              (id (make-ulid)))
          (when (funcall insert space (make-key :id id :hash (hash-key key) :label label))
            (return (values key id))))))

(defun create-delivery-key (space &key (label ""))
  (create-key space label #'new-delivery-key #'insert-delivery-key))

(defun create-management-key (space &key (label ""))
  (create-key space label #'new-management-key #'insert-management-key))

(defun create-inquiry-key (space &key (label ""))
  (create-key space label #'new-inquiry-key #'insert-inquiry-key))

(defun space-for-inquiry-key (key)
  (and (stringp key) (space-by-inquiry-key-hash (hash-key key))))

(defun space-for-delivery-key (key)
  (and (stringp key) (space-by-delivery-key-hash (hash-key key))))

(defun space-for-management-key (key)
  (and (stringp key) (space-by-management-key-hash (hash-key key))))

(defun management-key-label (key)
  (and (stringp key) (label-by-management-key-hash (hash-key key))))

(defun rotate-webhook-secret (space)
  (let ((secret (new-webhook-secret)))
    (set-webhook-secret space secret)
    secret))

(defun no-such-key (id)
  (fail 'not-found (text "Key ~a does not exist" id)))

(defun remove-delivery-key (space id)
  (or (delete-delivery-key space id) (no-such-key id)))

(defun remove-management-key (space id)
  (or (delete-management-key space id) (no-such-key id)))

(defun remove-inquiry-key (space id)
  (or (delete-inquiry-key space id) (no-such-key id)))
