(defpackage #:koya-server/infra/timezones
  (:use #:cl)
  (:import-from #:local-time #:reread-timezone-repository)
  (:import-from #:koya-server/log #:log-warn)
  (:export #:load-timezones))
(in-package #:koya-server/infra/timezones)

(defun system-repository ()
  (find-if #'uiop:directory-exists-p
           (list #p"/usr/share/zoneinfo/" local-time::*default-timezone-repository-path*)))

(defun read-repository (repository)
  (let ((local-time::*location-name->timezone* nil)
        (local-time::*abbreviated-subzone-name->timezone-list* nil))
    (reread-timezone-repository :timezone-repository repository)
    (values local-time::*location-name->timezone*
            local-time::*abbreviated-subzone-name->timezone-list*)))

(defun load-timezones (&optional (repository (system-repository)))
  (handler-case
      (if (null repository)
          (log-warn :koya.timezone "time zone database not loaded: /usr/share/zoneinfo/ is missing")
          (multiple-value-bind (names abbreviations) (read-repository repository)
            (setf local-time::*location-name->timezone* names
                  local-time::*abbreviated-subzone-name->timezone-list* abbreviations)))
    (error (e) (log-warn :koya.timezone "time zone database not loaded: ~a" e))))
