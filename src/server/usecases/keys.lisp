(defpackage #:koya-server/usecases/keys
  (:use #:cl)
  (:import-from #:koya-core/ulid
                #:make-ulid)
  (:import-from #:koya-server/domain/key
                #:make-key #:key-id #:key-label #:new-delivery-key #:new-management-key #:new-inquiry-key #:hash-key #:new-webhook-secret)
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
  (:import-from #:koya-server/log #:log-info)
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

(defun log-key (kind space key event)
  (log-info :koya.keys "~a key ~s (~a) of space ~a ~a"
            kind (substitute-if-not #\Space #'graphic-char-p (key-label key)) (key-id key) space event))

(defun create-key (kind space label new-key insert)
  (loop (let* ((key (funcall new-key))
               (made (make-key :id (make-ulid) :hash (hash-key key) :label label)))
          (when (funcall insert space made)
            (log-key kind space made "created")
            (return (values key (key-id made)))))))

(defun create-delivery-key (space &key (label ""))
  (create-key "delivery" space label #'new-delivery-key #'insert-delivery-key))

(defun create-management-key (space &key (label ""))
  (create-key "management" space label #'new-management-key #'insert-management-key))

(defun create-inquiry-key (space &key (label ""))
  (create-key "inquiry" space label #'new-inquiry-key #'insert-inquiry-key))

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
    (log-info :koya.keys "webhook secret of space ~a rotated" space)
    secret))

(defun remove-key (kind space id list delete)
  (let ((key (find id (funcall list space) :key #'key-id :test #'equal)))
    (unless (and key (funcall delete space id))
      (fail 'not-found (text "Key ~a does not exist" id)))
    (log-key kind space key "deleted")))

(defun remove-delivery-key (space id)
  (remove-key "delivery" space id #'list-delivery-keys #'delete-delivery-key))

(defun remove-management-key (space id)
  (remove-key "management" space id #'list-management-keys #'delete-management-key))

(defun remove-inquiry-key (space id)
  (remove-key "inquiry" space id #'list-inquiry-keys #'delete-inquiry-key))
