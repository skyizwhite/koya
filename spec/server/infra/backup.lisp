(defpackage #:koya-spec/server/infra/backup
  (:use #:cl #:rove)
  (:import-from #:koya-server/usecases/ports/backups #:backup-instance #:restore-instance)
  (:import-from #:koya-server/infra/main #:open-store #:close-store)
  (:import-from #:koya-server/infra/backup #:backup-refused)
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
             (backup-instance (under "backups/one/"))
             (ok (equal (space-names (under "backups/one/koya.db")) '("kept")))
             (ok (equal (read-file (under "backups/one/media/kept/a.png")) "kept image") "and the media"))
           (create-space "later")
           (write-file (under "data/media/later/b.png") "later image")
           (testing "a backup is not put back while the server has the database open"
             (ok (search "stop the server" (or (refusal (lambda () (restore-instance (under "backups/one/")))) "")))
             (ok (find "later" (space-names (db-file)) :test #'equal) "and nothing is changed")))
      (close-store))
    (testing "once it stops, the database and the media are what the backup holds"
      (restore-instance (under "backups/one/"))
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
    (ok (search "already exists" (or (refusal (lambda () (backup-instance (under "backups/taken/")))) "")))
    (ok (equal (read-file (under "backups/taken/note.txt")) "mine"))
    (ng (probe-file (under "backups/taken/koya.db")))))

(deftest what-is-no-backup-is-not-put-back
  (with-instance
    (open-store (namestring (db-file)))
    (close-store)
    (let ((before (space-names (db-file))))
      (write-file (under "backups/empty/note.txt") "no database here")
      (ok (search "not a koya backup" (or (refusal (lambda () (restore-instance (under "backups/empty/")))) "")))
      (ok (search "not a koya backup" (or (refusal (lambda () (restore-instance (under "backups/nowhere/")))) ""))
          "nor a directory that is not there")
      (write-file (under "backups/other/koya.db") "not a database")
      (ensure-directories-exist (under "backups/other/media/"))
      (ok (search "not a koya backup" (or (refusal (lambda () (restore-instance (under "backups/other/")))) ""))
          "nor a file that is not koya's database")
      (ok (equal (space-names (db-file)) before) "and the database is left as it was"))))

(defun failure (thunk)
  (handler-case (progn (funcall thunk) nil)
    (error (e) e)))

(defun fresh-instance ()
  (uiop:delete-directory-tree (under "data/") :validate t :if-does-not-exist :ignore)
  (open-store (namestring (db-file)))
  (create-space "kept")
  (close-store)
  (write-file (under "data/media/kept/a.png") "kept image"))

(deftest a-backup-is-taken-and-put-back-from-a-database-path-given-relative
  (let ((cwd (uiop:getcwd)))
    (ensure-directories-exist *root*)
    (unwind-protect
         (with-env (("KOYA_DB_PATH" "./data/koya.db") ("KOYA_MEDIA_DIR" "./data/media"))
           (uiop:chdir *root*)
           (let ((*default-pathname-defaults* *root*))
             (fresh-instance)
             (backup-instance "relative")
             (open-store "./data/koya.db")
             (create-space "later")
             (close-store)
             (restore-instance "relative")
             (ok (equal (space-names (db-file)) '("kept")))
             (ok (equal (read-file (under "data/media/kept/a.png")) "kept image"))))
      (uiop:chdir cwd))))

(deftest there-is-nothing-to-back-up-without-a-database
  (with-env (("KOYA_DB_PATH" (namestring (under "nowhere/koya.db")))
             ("KOYA_MEDIA_DIR" (namestring (under "nowhere/media/"))))
    (ok (search "there is no database" (or (refusal (lambda () (backup-instance (under "backups/none/")))) "")))
    (ng (probe-file (under "backups/none/")))))

(deftest a-backup-that-fails-leaves-nothing-to-restore
  (with-env (("KOYA_DB_PATH" (namestring (under "broken/koya.db")))
             ("KOYA_MEDIA_DIR" (namestring (under "broken/media/"))))
    (write-file (under "broken/koya.db") "not a database")
    (ok (failure (lambda () (backup-instance (under "backups/failed/")))))
    (ng (probe-file (under "backups/failed/")) "no backup")
    (ng (probe-file (under "backups/failed.partial/")) "and nothing half made")))

(deftest a-restore-that-fails-leaves-the-instance-as-it-was
  (with-instance
    (fresh-instance)
    (backup-instance (under "backups/good/"))
    (open-store (namestring (db-file)))
    (create-space "later")
    (close-store)
    (write-file (under "data/media/later/b.png") "later image")
    (write-file (under "data/media/.restoring") "in the way")
    (ok (failure (lambda () (restore-instance (under "backups/good/")))))
    (ok (equal (space-names (db-file)) '("kept" "later")) "the database is the one it had")
    (ok (equal (read-file (under "data/media/later/b.png")) "later image") "and so is the media")
    (ng (probe-file (format nil "~a.restoring" (namestring (db-file)))) "and nothing staged is left")
    (delete-file (under "data/media/.restoring"))))

(deftest a-backup-is-neither-made-nor-restored-in-the-media-it-copies
  (with-instance
    (fresh-instance)
    (ok (search "in or around the media" (or (refusal (lambda () (backup-instance (under "data/media/inside/")))) "")))
    (ng (probe-file (under "data/media/inside/")))
    (backup-instance (under "backups/kept/"))
    (uiop:copy-file (under "backups/kept/koya.db") (ensure-directories-exist (under "data/media/copy/koya.db")))
    (ensure-directories-exist (under "data/media/copy/media/"))
    (ok (search "in or around the media" (or (refusal (lambda () (restore-instance (under "data/media/copy/")))) "")))
    (ok (equal (read-file (under "data/media/kept/a.png")) "kept image") "which is left as it was")))

(deftest a-restore-cut-short-is-finished-by-restoring-again
  (with-instance
    (fresh-instance)
    (backup-instance (under "backups/again/"))
    (write-file (under "data/media/.old/kept/a.png") "moved aside")
    (write-file (under "data/media/.restoring/stale/s.png") "staged before")
    (write-file (format nil "~a.restoring" (namestring (db-file))) "staged before")
    (restore-instance (under "backups/again/"))
    (ok (equal (space-names (db-file)) '("kept")))
    (ok (equal (read-file (under "data/media/kept/a.png")) "kept image"))
    (ng (probe-file (under "data/media/stale/")) "nothing staged by the restore cut short comes in")
    (ng (probe-file (under "data/media/.old/")))
    (ng (probe-file (under "data/media/.restoring/")))))

(deftest a-database-reached-through-a-link-is-not-restored-under-its-server
  (with-env (("KOYA_DB_PATH" (namestring (under "linked/koya.db")))
             ("KOYA_MEDIA_DIR" (namestring (under "linked/media/"))))
    (open-store (namestring (ensure-directories-exist (under "real/store.db"))))
    (create-space "kept")
    (close-store)
    (ensure-directories-exist (under "linked/"))
    (sb-posix:symlink (namestring (under "real/store.db")) (namestring (under "linked/koya.db")))
    (backup-instance (under "backups/linked/"))
    (open-store (namestring (under "linked/koya.db")))
    (unwind-protect
         (ok (search "stop the server" (or (refusal (lambda () (restore-instance (under "backups/linked/")))) "")))
      (close-store))))

(deftest a-backup-a-newer-koya-took-is-not-put-back
  (with-instance
    (fresh-instance)
    (backup-instance (under "backups/newer/"))
    (open-store (namestring (db-file)))
    (create-space "later")
    (close-store)
    (let ((connection (connect :sqlite3 :database-name (namestring (under "backups/newer/koya.db")))))
      (unwind-protect
           (execute (prepare connection "INSERT INTO schema_version (version, applied_at) VALUES (99, 'now')"))
        (disconnect connection)))
    (let ((refusal (or (refusal (lambda () (restore-instance (under "backups/newer/")))) "")))
      (ok (search "version 99" refusal) "the backup's version is named")
      (ok (search "knows up to" refusal) "and the newest this koya knows"))
    (ok (equal (space-names (db-file)) '("kept" "later")) "and the database is left as it was")))
