(defpackage #:koya-spec/server/cli/commands
  (:use #:cl #:rove)
  (:import-from #:koya-server/cli/commands #:run-operator-command #:totp-code)
  (:import-from #:koya-server/infra/main #:open-store #:close-store)
  (:import-from #:koya-server/usecases/settings #:enable-totp)
  (:import-from #:koya-server/domain/totp #:totp #:unix-now)
  (:import-from #:koya-spec/server/main #:with-env))
(in-package #:koya-spec/server/cli/commands)

(defparameter *rfc-secret* "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")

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
               (ok (eql 2 (run-operator-command '("backup"))))
               (ok (eql 2 (run-operator-command (list "restore" backup "more")))))))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))

(deftest the-totp-code-is-the-one-the-login-takes-now
  (open-store ":memory:")
  (unwind-protect
       (progn
         (ok (null (totp-code)) "there is none while two-factor login is off")
         (enable-totp *rfc-secret*)
         (let ((now (unix-now)))
           (ok (member (totp-code) (list (totp *rfc-secret* :time now) (totp *rfc-secret* :time (+ now 30)))
                       :test #'equal)
               "the code of the secret two-factor login has"))
         (let ((now (unix-now)))
           (ok (member (totp-code "GEZDGNBVGY3TQOJQ")
                       (list (totp "GEZDGNBVGY3TQOJQ" :time now) (totp "GEZDGNBVGY3TQOJQ" :time (+ now 30)))
                       :test #'equal)
               "or of a secret given to it")))
    (close-store)))
