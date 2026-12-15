(defpackage #:koya-spec/server/fake-releases
  (:use #:cl)
  (:import-from #:koya-server/usecases/ports/releases #:latest-release)
  (:import-from #:koya-server/usecases/releases #:*release-check* #:make-release-check)
  (:export #:call-with-releases #:call-with-latest #:until))
(in-package #:koya-spec/server/fake-releases)

(defvar *releases* nil)

(defmethod latest-release :around (repository)
  (if *releases*
      (funcall *releases* repository)
      (call-next-method)))

(defun call-with-releases (releases thunk)
  (setf *releases* releases)
  (unwind-protect (let ((*release-check* (make-release-check)))
                    (funcall thunk))
    (setf *releases* nil)))

(defun call-with-latest (latest thunk)
  (call-with-releases (lambda (repository)
                        (and latest (values latest (format nil "~a/releases/tag/v~a" repository latest))))
                      thunk))

(defun until (thunk)
  (loop :repeat 500
        :do (let ((found (funcall thunk)))
              (when found (return found)))
            (sleep 0.01)))
