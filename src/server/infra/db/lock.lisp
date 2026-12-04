(defpackage #:koya-server/infra/db/lock
  (:use #:cl)
  (:import-from #:sb-posix)
  (:export #:share-store-lock
           #:release-store-lock
           #:call-with-store-to-itself))
(in-package #:koya-server/infra/db/lock)

(defconstant +lock-sh+ 1)
(defconstant +lock-ex+ 2)
(defconstant +lock-nb+ 4)

(defvar *held* nil)

(defun flock (fd operation)
  (zerop (sb-alien:alien-funcall
          (sb-alien:extern-alien "flock" (function sb-alien:int sb-alien:int sb-alien:int))
          fd operation)))

(defun open-lock (db-path)
  (let ((path (format nil "~a.lock" db-path)))
    (ensure-directories-exist path)
    (sb-posix:open path (logior sb-posix:o-rdwr sb-posix:o-creat) #o600)))

(defun share-store-lock (db-path)
  (release-store-lock)
  (let ((fd (open-lock db-path)))
    (flock fd +lock-sh+)
    (setf *held* fd)))

(defun release-store-lock ()
  (when *held*
    (sb-posix:close *held*)
    (setf *held* nil)))

(defun call-with-store-to-itself (db-path thunk otherwise)
  (let ((fd (open-lock db-path)))
    (unwind-protect
         (if (flock fd (logior +lock-ex+ +lock-nb+))
             (funcall thunk)
             (funcall otherwise))
      (sb-posix:close fd))))
