(defpackage #:koya-spec/server/usecases/keys
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/domain/errors #:not-found)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/keys
                #:create-delivery-key #:remove-delivery-key
                #:create-management-key #:remove-management-key #:list-management-keys
                #:create-inquiry-key #:remove-inquiry-key)
  (:import-from #:koya-server/usecases/ports/keys #:delete-delivery-key #:delete-management-key #:delete-inquiry-key))
(in-package #:koya-spec/server/usecases/keys)

(setup
  (connect-db ":memory:")
  (migrate)
  (create-space "site")
  (create-space "other"))

(teardown
  (disconnect-db))

(defvar *before-delete* nil)

(defun meanwhile ()
  (let ((then *before-delete*))
    (when then
      (setf *before-delete* nil)
      (bt2:join-thread (bt2:make-thread then)))))

(defmethod delete-delivery-key :around ((space string) id)
  (meanwhile)
  (call-next-method))

(defmethod delete-management-key :around ((space string) id)
  (meanwhile)
  (call-next-method))

(defmethod delete-inquiry-key :around ((space string) id)
  (meanwhile)
  (call-next-method))

(deftest a-key-deleted-by-another-while-it-is-removed-is-not-found
  (dolist (kind (list (list #'create-delivery-key #'remove-delivery-key #'delete-delivery-key)
                      (list #'create-management-key #'remove-management-key #'delete-management-key)
                      (list #'create-inquiry-key #'remove-inquiry-key #'delete-inquiry-key)))
    (destructuring-bind (make remove delete) kind
      (let ((id (nth-value 1 (funcall make "site"))))
        (setf *before-delete* (lambda () (funcall delete "site" id)))
        (ok (signals (funcall remove "site" id) 'not-found)
            "a removal that finds the key already deleted by another is not taken for the one that deleted it")))))

(deftest a-key-is-removed-only-from-its-space
  (let ((id (nth-value 1 (create-management-key "other"))))
    (ok (signals (remove-management-key "site" id) 'not-found))
    (ok (= 1 (length (list-management-keys "other"))))))
