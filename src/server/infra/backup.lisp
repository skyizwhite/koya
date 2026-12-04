(defpackage #:koya-server/infra/backup
  (:use #:cl)
  (:import-from #:dbi #:connect #:disconnect #:do-sql #:prepare #:execute #:fetch)
  (:import-from #:koya-server/infra/env #:db-path #:media-dir)
  (:import-from #:koya-server/infra/db/lock #:call-with-store-to-itself)
  (:export #:backup-refused
           #:backup-instance
           #:restore-instance))
(in-package #:koya-server/infra/backup)

(define-condition backup-refused (error)
  ((message :initarg :message :reader backup-refused-message))
  (:report (lambda (c s) (write-string (backup-refused-message c) s))))

(defun refuse (control &rest args)
  (error 'backup-refused :message (apply #'format nil control args)))

(defun media-root ()
  (uiop:ensure-directory-pathname (media-dir)))

(defun copy-directory (from to)
  (ensure-directories-exist to)
  (dolist (file (uiop:directory-files from))
    (uiop:copy-file file (merge-pathnames (file-namestring file) to)))
  (dolist (directory (uiop:subdirectories from))
    (copy-directory directory (merge-pathnames (format nil "~a/" (car (last (pathname-directory directory)))) to))))

(defun call-with-database (path function)
  (let ((connection (connect :sqlite3 :database-name (namestring path))))
    (unwind-protect (funcall function connection)
      (disconnect connection))))

(defun koya-database-p (path)
  (handler-case
      (call-with-database path (lambda (connection)
                                 (fetch (execute (prepare connection "SELECT count(*) FROM spaces")))
                                 t))
    (error () nil)))

(defun backup-instance (directory)
  (let ((directory (uiop:ensure-directory-pathname directory)))
    (when (probe-file directory)
      (refuse "~a already exists: a backup is made in a directory of its own" directory))
    (unless (probe-file (db-path))
      (refuse "there is no database at ~a to back up" (db-path)))
    (ensure-directories-exist directory)
    (call-with-database (db-path)
                        (lambda (connection)
                          (do-sql connection "VACUUM INTO ?"
                            (list (namestring (merge-pathnames "koya.db" directory))))))
    (copy-directory (media-root) (merge-pathnames "media/" directory))
    directory))

(defun restore-instance (directory)
  (let* ((directory (uiop:ensure-directory-pathname directory))
         (database (merge-pathnames "koya.db" directory))
         (media (merge-pathnames "media/" directory)))
    (unless (and (probe-file database) (uiop:directory-exists-p media) (koya-database-p database))
      (refuse "~a is not a koya backup: it has no koya.db and media/ made by koya backup" directory))
    (call-with-store-to-itself
     (db-path)
     (lambda ()
       (dolist (suffix '("-wal" "-shm"))
         (uiop:delete-file-if-exists (format nil "~a~a" (db-path) suffix)))
       (let ((incoming (format nil "~a.restoring" (db-path))))
         (uiop:copy-file database incoming)
         (uiop:rename-file-overwriting-target incoming (db-path)))
       (uiop:delete-directory-tree (media-root) :validate t :if-does-not-exist :ignore)
       (copy-directory media (media-root))
       directory)
     (lambda ()
       (refuse "the server has the database at ~a open: stop the server, then restore" (db-path))))))
