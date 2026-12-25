(defpackage #:koya-spec/server/cli/commands
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/places #:fresh-directory)
  (:import-from #:koya-server/cli/commands #:run-operator-command)
  (:import-from #:koya-server/infra/main #:open-store #:close-store)
  (:import-from #:koya-server/usecases/auth #:check-login)
  (:import-from #:koya-server/usecases/settings #:enable-totp #:totp-enabled-p)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/schema #:deploy)
  (:import-from #:koya-server/usecases/ports/spaces #:find-model)
  (:import-from #:koya-server/usecases/ports/sessions #:make-session-store)
  (:import-from #:koya-server/infra/db/migrations #:known-version #:newer-database)
  (:import-from #:lack/middleware/session/store #:fetch-session #:store-session)
  (:import-from #:koya-server/usecases/ports/inquiries #:insert-inquiry #:model-inquiries)
  (:import-from #:koya-server/domain/inquiry #:make-inquiry #:inquiry-id)
  (:import-from #:koya-core/schema #:make-schema #:make-model #:make-field)
  (:import-from #:koya-spec/server/logs #:logged)
  (:import-from #:koya-spec/server/overrides #:with-env)
  (:import-from #:dbi #:connect #:disconnect #:do-sql))
(in-package #:koya-spec/server/cli/commands)

(deftest backup-and-restore-exit-with-what-they-did
  (let ((root (fresh-directory "command-spec")))
    (unwind-protect
         (with-env (("KOYA_DB_PATH" (namestring (merge-pathnames "data/koya.db" root)))
                    ("KOYA_MEDIA_DIR" (namestring (merge-pathnames "data/media/" root))))
           (open-store (namestring (merge-pathnames "data/koya.db" root)))
           (close-store)
           (let ((backup (namestring (merge-pathnames "backup/" root))))
             (ok (eql 0 (run-operator-command (list "backup" backup))))
             (ok (probe-file (merge-pathnames "backup/koya.db" root)))
             (ok (eql 0 (run-operator-command (list "restore" backup))))
             (testing "a refusal or a failure exits with 1"
               (ok (eql 1 (run-operator-command (list "backup" backup))))
               (ok (eql 1 (run-operator-command (list "restore" (namestring (merge-pathnames "nowhere/" root)))))))
             (testing "a command it does not know, or one without its one directory, exits with 2"
               (ok (eql 2 (run-operator-command '("nope"))))
               (ok (eql 2 (run-operator-command '("--version" "more"))))
               (ok (eql 2 (run-operator-command '("backup"))))
               (ok (eql 2 (run-operator-command (list "restore" backup "more")))))))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))

(defparameter *secret* "command-spec-secret-long-enough-to-log-in")

(defun exit-and-log (&rest arguments)
  (let* ((code nil)
         (log (logged (lambda () (setf code (run-operator-command arguments))))))
    (values code log)))

(defmacro with-stored ((path) &body body)
  `(progn
     (open-store ,path)
     (unwind-protect (progn ,@body)
       (close-store))))

(deftest a-lost-authenticator-is-recovered-from-with-the-server-stopped
  (let* ((root (fresh-directory "command-spec"))
         (database (namestring (merge-pathnames "data/koya.db" root))))
    (unwind-protect
         (with-env (("KOYA_DB_PATH" database) ("KOYA_SECRET" *secret*))
           (testing "without a database there is nothing to turn it off in"
             (multiple-value-bind (code log) (exit-and-log "disable-two-factor")
               (ok (eql 1 code))
               (ok (search "[ERROR] <KOYA.AUTH>: there is no database at" log)))
             (ng (probe-file database) "and none is made"))
           (with-stored (database)
             (enable-totp "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")
             (create-space "website")
             (deploy "website" (make-schema :models (list (make-model "contact" :inquiry (list (make-field :email :text))
                                                                      :statuses '("New")))))
             (insert-inquiry (make-inquiry :id "kept" :space "website" :model "contact" :status "New"
                                           :data '(:email "a@example.com")
                                           :created-at "2026-12-25T00:00:00.000Z" :updated-at "2026-12-25T00:00:00.000Z"))
             (store-session (make-session-store) "sid" (make-hash-table :test 'equal))
             (testing "it is refused while the server has the database open"
               (multiple-value-bind (code log) (exit-and-log "disable-two-factor")
                 (ok (eql 1 code))
                 (ok (search "stop the server" log)))
               (ok (totp-enabled-p) "and changes nothing")))
           (testing "it takes no argument"
             (ok (eql 2 (run-operator-command '("disable-two-factor" "now")))))
           (testing "once the server stops, it is turned off, an inquiry model there or not"
             (multiple-value-bind (code log)
                 (let ((koya-server/infra/db/migrations::*migrations*
                         (append koya-server/infra/db/migrations::*migrations*
                                 (list (list (1+ (known-version)) "CREATE TABLE probe (x TEXT)")))))
                   (exit-and-log "disable-two-factor"))
               (ok (eql 0 code))
               (ok (search "[INFO ] <KOYA.AUTH>: two-factor login is turned off" log))))
           (ok (handler-case (with-stored (database) t)
                 (newer-database () nil))
               "by a newer koya too, it applies no migration, so the server that was stopped still starts")
           (with-stored (database)
             (ng (fetch-session (make-session-store) "sid") "every session is ended")
             (ok (eq t (check-login *secret* nil)) "the owner secret alone logs in")
             (ok (find-model "website" "contact") "the inquiry model is kept")
             (ok (equal (mapcar #'inquiry-id (model-inquiries "website" "contact")) '("kept")) "and so are its inquiries"))
           (testing "where it is off already, it succeeds and says so"
             (multiple-value-bind (code log) (exit-and-log "disable-two-factor")
               (ok (eql 0 code))
               (ok (search "[INFO ] <KOYA.AUTH>: two-factor login was already off" log))))
           (testing "a database a newer koya migrated is left to that koya"
             (with-stored (database)
               (enable-totp "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"))
             (let ((connection (connect :sqlite3 :database-name database)))
               (unwind-protect
                    (progn
                      (do-sql connection "INSERT INTO schema_version (version, applied_at) VALUES (99, 'now')")
                      (multiple-value-bind (code log) (exit-and-log "disable-two-factor")
                        (ok (eql 1 code))
                        (ok (search "version 99" log)))
                      (do-sql connection "DELETE FROM schema_version WHERE version = 99"))
                 (disconnect connection)))
             (with-stored (database)
               (ok (totp-enabled-p) "and changes nothing"))))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))
