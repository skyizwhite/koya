(defpackage #:koya-spec/server/usecases/keys
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/domain/errors #:not-found)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/keys
                #:create-delivery-key #:remove-delivery-key
                #:create-management-key #:remove-management-key #:list-management-keys
                #:create-inquiry-key #:remove-inquiry-key #:rotate-webhook-secret)
  (:import-from #:koya-spec/server/logs #:logged)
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

(deftest a-key-made-or-removed-is-logged-without-the-key
  (loop :for (kind make remove) :in (list (list "delivery" #'create-delivery-key #'remove-delivery-key)
                                          (list "management" #'create-management-key #'remove-management-key)
                                          (list "inquiry" #'create-inquiry-key #'remove-inquiry-key))
        :do (let* ((key nil)
                   (id nil)
                   (log (logged (lambda () (multiple-value-setq (key id) (funcall make "site" :label "CI")))))
                   (named (format nil "[INFO ] <KOYA.KEYS>: ~a key \"CI\" (~a) of space site " kind id)))
              (ok (search (format nil "~acreated" named) log) (format nil "~a, by its label and id" kind))
              (ng (search key log) "never the key")
              (ok (search (format nil "~adeleted" named)
                          (logged (lambda () (funcall remove "site" id)))))))
  (ok (string= (logged (lambda () (ignore-errors (remove-delivery-key "site" "no-such-key")))) "")
      "a key that is not there is not logged as deleted"))

(deftest a-key-s-label-cannot-start-a-line-of-the-log
  (let* ((id nil)
         (label (format nil "CI~c~cforged" #\Return #\Newline)))
    (flet ((one-line-p (log)
             (and (search "\"CI  forged\"" log) (= 1 (count #\Newline log)) (null (find #\Return log)))))
      (ok (one-line-p (logged (lambda () (setf id (nth-value 1 (create-delivery-key "site" :label label)))))))
      (ok (one-line-p (logged (lambda () (remove-delivery-key "site" id))))))))

(deftest a-rotated-webhook-secret-is-logged-without-the-secret
  (let* ((secret nil)
         (log (logged (lambda () (setf secret (rotate-webhook-secret "site"))))))
    (ok (search "[INFO ] <KOYA.KEYS>: webhook secret of space site rotated" log))
    (ng (search secret log))))
