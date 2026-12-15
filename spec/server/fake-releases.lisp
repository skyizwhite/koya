(defpackage #:koya-spec/server/fake-releases
  (:use #:cl)
  (:import-from #:koya-server/usecases/ports/releases #:latest-release)
  (:export #:*releases*))
(in-package #:koya-spec/server/fake-releases)

(defvar *releases* nil)

(defmethod latest-release :around (repository)
  (if *releases*
      (funcall *releases* repository)
      (call-next-method)))
