(defpackage #:koya-server/usecases/releases
  (:use #:cl)
  (:import-from #:koya-server/usecases/ports/releases #:latest-release)
  (:export #:release-status))
(in-package #:koya-server/usecases/releases)

(defun release-status (version repository)
  (multiple-value-bind (latest url) (latest-release repository)
    (values (cond ((null latest) :unknown)
                  ((uiop:version< version latest) :behind)
                  (t :current))
            latest
            url)))
