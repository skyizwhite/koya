(defpackage #:koya-server/web/lib/display
  (:use #:cl)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:koya-server/usecases/lib/timezone #:format-local)
  (:import-from #:koya-server/usecases/settings #:display-timezone)
  (:import-from #:koya-server/usecases/actor #:+owner+ #:actor-key-label)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:short-time
           #:caller-name))
(in-package #:koya-server/web/lib/display)

(defun short-time (iso)
  (format-local iso :timezone (display-timezone)))

(defun caller-name (by)
  (let ((by (or by "")))
    (multiple-value-bind (label keyp) (actor-key-label by)
      (cond ((string= by +owner+) (say "Admin UI"))
            ((not keyp) by)
            ((blank-p label) (say "API"))
            (t (say "API (~a)" label))))))
