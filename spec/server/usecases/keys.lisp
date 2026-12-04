(defpackage #:koya-spec/server/usecases/keys
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/domain/errors #:not-found)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/keys
                #:create-delivery-key #:remove-delivery-key #:list-delivery-keys
                #:create-management-key #:remove-management-key #:list-management-keys)
  (:import-from #:koya-spec/server/threads #:at-once))
(in-package #:koya-spec/server/usecases/keys)

(setup
  (connect-db ":memory:")
  (migrate)
  (create-space "site")
  (create-space "other"))

(teardown
  (disconnect-db))

(deftest a-key-removed-at-once-is-removed-once
  (dolist (kind (list (list #'create-delivery-key #'remove-delivery-key #'list-delivery-keys)
                      (list #'create-management-key #'remove-management-key #'list-management-keys)))
    (destructuring-bind (make remove listed) kind
      (let* ((id (nth-value 1 (funcall make "site")))
             (outcomes (at-once 4 (lambda () (funcall remove "site" id)))))
        (ok (= 1 (count-if-not (lambda (o) (typep o 'error)) outcomes)) "one removal removes the key")
        (ok (= 3 (count-if (lambda (o) (typep o 'not-found)) outcomes)) "the others find it gone")
        (ok (null (funcall listed "site")))))))

(deftest a-key-is-removed-only-from-its-space
  (let ((id (nth-value 1 (create-management-key "other"))))
    (ok (signals (remove-management-key "site" id) 'not-found))
    (ok (= 1 (length (list-management-keys "other"))))))
