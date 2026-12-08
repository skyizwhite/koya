(defpackage #:koya-spec/server/cli/commands
  (:use #:cl #:rove)
  (:import-from #:koya-server/cli/commands #:run-operator-command)
  (:import-from #:koya-server/infra/main #:open-store #:close-store)
  (:import-from #:koya-spec/server/main #:with-env))
(in-package #:koya-spec/server/cli/commands)

(deftest backup-and-restore-exit-with-what-they-did
  (let ((root (uiop:ensure-directory-pathname
               (format nil "~a/koya-command-spec-~a-~a/" (or (uiop:getenv "TMPDIR") "/tmp")
                       (get-universal-time) (random 1000000)))))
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
