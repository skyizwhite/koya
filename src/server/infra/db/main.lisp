(uiop:define-package #:koya-server/infra/db
  (:nicknames #:koya-server/infra/db/main)
  (:use #:cl)
  (:import-from #:koya-server/infra/db/connection #:*db* #:connect-db #:disconnect-db #:with-db-lock)
  (:import-from #:koya-server/infra/db/migrations #:migrate #:refuse-a-newer-database #:newer-database)
  (:import-from #:koya-server/infra/db/lock #:share-store-lock #:release-store-lock #:call-with-store-to-itself)
  (:import-from #:koya-server/infra/db/schema-dump #:write-snapshot)
  (:import-from #:koya-server/infra/db/contents)
  (:import-from #:koya-server/infra/db/inquiries)
  (:import-from #:koya-server/infra/db/content-revisions)
  (:import-from #:koya-server/infra/db/schema-store)
  (:import-from #:koya-server/infra/db/schema-deploys)
  (:import-from #:koya-server/infra/db/delivery-keys)
  (:import-from #:koya-server/infra/db/management-keys)
  (:import-from #:koya-server/infra/db/inquiry-keys)
  (:import-from #:koya-server/infra/db/media)
  (:import-from #:koya-server/infra/db/webhook-deliveries)
  (:import-from #:koya-server/infra/db/settings)
  (:import-from #:koya-server/infra/db/sessions #:purge-expired-sessions)
  (:import-from #:koya-server/infra/env #:db-path)
  (:import-from #:koya-server/usecases/ports/store #:call-with-stopped-store)
  (:import-from #:koya-server/log #:log-info)
  (:export #:newer-database
           #:open-store
           #:close-store
           #:write-snapshot))
(in-package #:koya-server/infra/db)

(defun open-store (path)
  (with-db-lock
    (unless (string= path ":memory:")
      (share-store-lock path))
    (let ((opened nil))
      (unwind-protect
           (progn
             (connect-db path)
             (let ((applied (migrate)))
               (when applied (log-info :koya.db "applied migrations ~{~a~^, ~}" applied)))
             (purge-expired-sessions)
             (setf opened t))
        (unless opened
          (close-store))))))

(defun close-store ()
  (disconnect-db)
  (release-store-lock))

(defmethod call-with-stopped-store (thunk)
  (let ((path (db-path)))
    (unless (uiop:file-exists-p (uiop:parse-native-namestring path))
      (error "there is no database at ~a" path))
    (call-with-store-to-itself
     path
     (lambda ()
       (let ((*db* nil))
         (unwind-protect
              (progn
                (connect-db path)
                (refuse-a-newer-database)
                (funcall thunk))
           (disconnect-db))))
     (lambda ()
       (error "a server has the database at ~a open: stop the server first" path)))))
