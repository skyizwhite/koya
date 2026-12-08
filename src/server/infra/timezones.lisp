(defpackage #:koya-server/infra/timezones
  (:use #:cl)
  (:import-from #:local-time #:reread-timezone-repository)
  (:import-from #:koya-server/log #:log-warn)
  (:export #:load-timezones))
(in-package #:koya-server/infra/timezones)

(defun system-repository ()
  (let ((system #p"/usr/share/zoneinfo/"))
    (if (probe-file system) system local-time::*default-timezone-repository-path*)))

(defun load-timezones (&optional (repository (system-repository)))
  (handler-case (reread-timezone-repository :timezone-repository repository)
    (error (e) (log-warn :koya.timezone "time zone database not loaded, UTC only: ~a" e))))
