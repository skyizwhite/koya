(defpackage #:koya-spec/server/infra/backup
  (:use #:cl #:rove)
  (:import-from #:koya-server #:backup #:restore #:run-command)
  (:import-from #:koya-server/infra/main #:open-store #:close-store #:backup-refused)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-spec/server/main #:with-env)
  (:import-from #:dbi #:connect #:disconnect #:fetch-all #:execute #:prepare))
(in-package #:koya-spec/server/infra/backup)

(defvar *root*
  (uiop:ensure-directory-pathname
   (format nil "~a/koya-backup-spec-~a-~a/" (or (uiop:getenv "TMPDIR") "/tmp") (get-universal-time) (random 1000000))))

(defun under (name) (merge-pathnames name *root*))

(defun db-file () (under "data/koya.db"))

(defmacro with-instance (&body body)
  `(with-env (("KOYA_DB_PATH" (namestring (db-file)))
              ("KOYA_MEDIA_DIR" (namestring (under "data/media/"))))
     ,@body))

(defun write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string text out)))

(defun read-file (path)
  (and (probe-file path) (uiop:read-file-string path)))

(defun space-names (path)
  (let ((connection (connect :sqlite3 :database-name (namestring path))))
    (unwind-protect
         (sort (mapcar (lambda (row) (getf row :|name|))
                       (fetch-all (execute (prepare connection "SELECT name FROM spaces"))))
               #'string<)
      (disconnect connection))))

(defun refusal (thunk)
  (handler-case (progn (funcall thunk) nil)
    (backup-refused (e) (princ-to-string e))))

(teardown
  (uiop:delete-directory-tree *root* :validate t :if-does-not-exist :ignore))

(deftest a-backup-is-taken-while-the-server-runs-and-put-back-once-it-stops
  (with-instance
    (open-store (namestring (db-file)))
    (unwind-protect
         (progn
           (create-space "kept")
           (write-file (under "data/media/kept/a.png") "kept image")
           (testing "a backup holds every write, those still in the write-ahead log too"
             (backup (under "backups/one/"))
             (ok (equal (space-names (under "backups/one/koya.db")) '("kept")))
             (ok (equal (read-file (under "backups/one/media/kept/a.png")) "kept image") "and the media"))
           (create-space "later")
           (write-file (under "data/media/later/b.png") "later image")
           (testing "a backup is not put back while the server has the database open"
             (ok (search "stop the server" (or (refusal (lambda () (restore (under "backups/one/")))) "")))
             (ok (find "later" (space-names (db-file)) :test #'equal) "and nothing is changed")))
      (close-store))
    (testing "once it stops, the database and the media are what the backup holds"
      (restore (under "backups/one/"))
      (ng (probe-file (format nil "~a-wal" (namestring (db-file)))) "no write-ahead log of the old database is left")
      (ok (equal (space-names (db-file)) '("kept")))
      (ok (equal (read-file (under "data/media/kept/a.png")) "kept image"))
      (ng (probe-file (under "data/media/later/b.png")) "media made after the backup is gone"))
    (testing "and the server starts on it"
      (open-store (namestring (db-file)))
      (close-store))))

(deftest a-backup-does-not-write-over-what-is-there
  (with-instance
    (write-file (under "backups/taken/note.txt") "mine")
    (ok (search "already exists" (or (refusal (lambda () (backup (under "backups/taken/")))) "")))
    (ok (equal (read-file (under "backups/taken/note.txt")) "mine"))
    (ng (probe-file (under "backups/taken/koya.db")))))

(deftest what-is-no-backup-is-not-put-back
  (with-instance
    (open-store (namestring (db-file)))
    (close-store)
    (let ((before (space-names (db-file))))
      (write-file (under "backups/empty/note.txt") "no database here")
      (ok (search "not a koya backup" (or (refusal (lambda () (restore (under "backups/empty/")))) "")))
      (ok (search "not a koya backup" (or (refusal (lambda () (restore (under "backups/nowhere/")))) ""))
          "nor a directory that is not there")
      (write-file (under "backups/other/koya.db") "not a database")
      (ensure-directories-exist (under "backups/other/media/"))
      (ok (search "not a koya backup" (or (refusal (lambda () (restore (under "backups/other/")))) ""))
          "nor a file that is not koya's database")
      (ok (equal (space-names (db-file)) before) "and the database is left as it was"))))

(deftest the-executable-backs-up-and-restores
  (with-instance
    (open-store (namestring (db-file)))
    (close-store)
    (ok (eql 0 (run-command (list "backup" (namestring (under "backups/cli/"))))))
    (ok (probe-file (under "backups/cli/koya.db")))
    (ok (eql 0 (run-command (list "restore" (namestring (under "backups/cli/"))))))
    (testing "a refusal is a failure"
      (ok (eql 1 (run-command (list "backup" (namestring (under "backups/cli/")))))))
    (testing "and so is a command it does not know, or one missing its directory"
      (ok (eql 2 (run-command '("nope"))))
      (ok (eql 2 (run-command '("backup"))))
      (ok (eql 2 (run-command (list "restore" "a" "b")))))))
