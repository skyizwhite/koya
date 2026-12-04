(defpackage #:koya-server/infra/db/lock
  (:use #:cl)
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
    (open path :direction :output :if-exists :append :if-does-not-exist :create)))

(defun lock (stream operation)
  (flock (sb-sys:fd-stream-fd stream) operation))

(defun share-store-lock (db-path)
  (release-store-lock)
  (let ((stream (open-lock db-path)))
    (lock stream +lock-sh+)
    (setf *held* stream)))

(defun release-store-lock ()
  (when *held*
    (close *held*)
    (setf *held* nil)))

(defun call-with-store-to-itself (db-path thunk otherwise)
  (let ((stream (open-lock db-path)))
    (unwind-protect
         (if (lock stream (logior +lock-ex+ +lock-nb+))
             (funcall thunk)
             (funcall otherwise))
      (close stream))))
