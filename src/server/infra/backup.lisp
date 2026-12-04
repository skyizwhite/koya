(defpackage #:koya-server/infra/backup
  (:use #:cl)
  (:import-from #:dbi #:connect #:disconnect #:do-sql #:prepare #:execute #:fetch)
  (:import-from #:koya-server/infra/env #:db-path #:media-dir)
  (:import-from #:koya-server/infra/db/lock #:call-with-store-to-itself)
  (:import-from #:koya-server/infra/db/migrations #:known-version)
  (:export #:backup-refused
           #:backup-instance
           #:restore-instance))
(in-package #:koya-server/infra/backup)

(define-condition backup-refused (error)
  ((message :initarg :message :reader backup-refused-message))
  (:report (lambda (c s) (write-string (backup-refused-message c) s))))

(defun refuse (control &rest args)
  (error 'backup-refused :message (apply #'format nil control args)))

(defun absolute (path &key directory)
  (let ((path (if (pathnamep path)
                  path
                  (uiop:parse-native-namestring path :ensure-directory directory))))
    (uiop:truenamize (uiop:merge-pathnames* (if directory (uiop:ensure-directory-pathname path) path)
                                            (uiop:getcwd)))))

(defun native (path)
  (string-right-trim "/" (uiop:native-namestring path)))

(defun beside (path suffix &key directory)
  (absolute (format nil "~a~a" (native path) suffix) :directory directory))

(defun database-file () (absolute (db-path)))

(defun media-root () (absolute (media-dir) :directory t))

(defun overlapping-p (a b)
  (or (uiop:subpathp a b) (uiop:subpathp b a)))

(defun entries (directory)
  (append (uiop:directory-files directory) (uiop:subdirectories directory)))

(defun entry-name (entry)
  (if (uiop:directory-pathname-p entry)
      (car (last (pathname-directory entry)))
      (file-namestring entry)))

(defun copy-directory (from to)
  (ensure-directories-exist to)
  (dolist (file (uiop:directory-files from))
    (uiop:copy-file file (merge-pathnames (file-namestring file) to)))
  (dolist (directory (uiop:subdirectories from))
    (copy-directory directory (merge-pathnames (format nil "~a/" (car (last (pathname-directory directory)))) to))))

(defun move (from to)
  (unless (zerop (sb-alien:alien-funcall
                  (sb-alien:extern-alien "rename" (function sb-alien:int sb-alien:c-string sb-alien:c-string))
                  (native from) (native to)))
    (error "could not move ~a to ~a" (native from) (native to))))

(defun call-with-database (path function)
  (let ((connection (connect :sqlite3 :database-name (native path))))
    (unwind-protect (funcall function connection)
      (disconnect connection))))

(defun koya-database-p (path)
  (handler-case
      (call-with-database path (lambda (connection)
                                 (fetch (execute (prepare connection "SELECT count(*) FROM spaces")))
                                 t))
    (error () nil)))

(defun database-version (path)
  (call-with-database path (lambda (connection)
                             (or (getf (fetch (execute (prepare connection "SELECT MAX(version) AS version FROM schema_version")))
                                       :|version|)
                                 0))))

(defun call-cleaning-up (thunk cleanup)
  (let ((done nil))
    (unwind-protect (multiple-value-prog1 (funcall thunk) (setf done t))
      (unless done (funcall cleanup)))))

(defun backup-instance (directory)
  (let* ((directory (absolute directory :directory t))
         (partial (beside directory ".partial" :directory t))
         (database (database-file)))
    (when (probe-file directory)
      (refuse "~a already exists: a backup is made in a directory of its own" (native directory)))
    (when (probe-file partial)
      (refuse "~a is left from a backup that did not finish: remove it first" (native partial)))
    (when (overlapping-p directory (media-root))
      (refuse "a backup is not made in or around the media it copies, ~a" (native (media-root))))
    (unless (probe-file database)
      (refuse "there is no database at ~a to back up" (native database)))
    (call-cleaning-up
     (lambda ()
       (ensure-directories-exist partial)
       (call-with-database database
                           (lambda (connection)
                             (do-sql connection "VACUUM INTO ?" (list (native (merge-pathnames "koya.db" partial))))))
       (copy-directory (media-root) (merge-pathnames "media/" partial))
       (move partial directory)
       directory)
     (lambda ()
       (uiop:delete-directory-tree partial :validate t :if-does-not-exist :ignore)))))

(defun put-in-place (staged-database staged-media database media)
  (dolist (suffix '("-wal" "-shm"))
    (uiop:delete-file-if-exists (beside database suffix)))
  (move staged-database database)
  (let ((old (merge-pathnames ".old/" media)))
    (ensure-directories-exist old)
    (dolist (entry (entries media))
      (unless (member (entry-name entry) '(".old" ".restoring") :test #'equal)
        (move entry (merge-pathnames (entry-name entry) old))))
    (dolist (entry (entries staged-media))
      (move entry (merge-pathnames (entry-name entry) media)))
    (uiop:delete-directory-tree old :validate t)
    (uiop:delete-directory-tree staged-media :validate t)))

(defun restore-instance (directory)
  (let* ((directory (absolute directory :directory t))
         (backup-database (merge-pathnames "koya.db" directory))
         (backup-media (merge-pathnames "media/" directory))
         (database (database-file))
         (media (media-root)))
    (when (overlapping-p directory media)
      (refuse "a backup is not restored from in or around the media it replaces, ~a" (native media)))
    (unless (and (probe-file backup-database) (uiop:directory-exists-p backup-media)
                 (koya-database-p backup-database))
      (refuse "~a is not a koya backup: it has no koya.db and media/ made by koya backup" (native directory)))
    (let ((version (database-version backup-database)))
      (when (> version (known-version))
        (refuse "~a was taken by a newer koya: its database is at version ~a, and this koya knows up to ~a, so restore it with that koya"
                (native directory) version (known-version))))
    (call-with-store-to-itself
     (db-path)
     (lambda ()
       (let ((staged-database (beside database ".restoring"))
             (staged-media (merge-pathnames ".restoring/" media)))
         (uiop:delete-file-if-exists staged-database)
         (dolist (left '(".restoring/" ".old/"))
           (uiop:delete-directory-tree (merge-pathnames left media) :validate t :if-does-not-exist :ignore))
         (call-cleaning-up
          (lambda ()
            (uiop:copy-file backup-database staged-database)
            (copy-directory backup-media staged-media))
          (lambda ()
            (uiop:delete-file-if-exists staged-database)
            (uiop:delete-directory-tree staged-media :validate t :if-does-not-exist :ignore)))
         (put-in-place staged-database staged-media database media)
         directory))
     (lambda ()
       (refuse "the server has the database at ~a open: stop the server, then restore" (native database))))))
