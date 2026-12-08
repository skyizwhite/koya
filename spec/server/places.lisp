(defpackage #:koya-spec/server/places
  (:use #:cl)
  (:import-from #:usocket #:socket-listen #:socket-close #:get-local-port)
  (:import-from #:sb-posix #:mkdtemp)
  (:export #:free-port #:fresh-directory))
(in-package #:koya-spec/server/places)

(defun free-port ()
  (let ((socket (socket-listen "127.0.0.1" 0)))
    (unwind-protect (get-local-port socket)
      (socket-close socket))))

(defun fresh-directory (name)
  (uiop:ensure-directory-pathname
   (mkdtemp (format nil "~a/koya-~a-XXXXXX" (string-right-trim "/" (or (uiop:getenv "TMPDIR") "/tmp")) name))))
