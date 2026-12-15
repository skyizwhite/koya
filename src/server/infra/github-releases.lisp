(defpackage #:koya-server/infra/github-releases
  (:use #:cl)
  (:import-from #:dexador)
  (:import-from #:cl-ppcre #:register-groups-bind)
  (:import-from #:koya-server/log #:log-warn)
  (:import-from #:koya-server/usecases/ports/releases #:latest-release))
(in-package #:koya-server/infra/github-releases)

(defparameter *call-seconds* 5)

(defun latest-release-location (repository)
  (sb-sys:with-deadline (:seconds *call-seconds*)
    (gethash "location"
             (nth-value 2 (dexador:request (format nil "~a/releases/latest" repository)
                                           :method :head :headers '(("User-Agent" . "koya"))
                                           :connect-timeout *call-seconds* :read-timeout *call-seconds*
                                           :max-redirects 0 :use-connection-pool nil)))))

(defun release-version (repository location)
  (let ((tags (format nil "~a/releases/tag/" repository)))
    (when (uiop:string-prefix-p tags location)
      (register-groups-bind (version) ("\\Av([0-9]+\\.[0-9]+\\.[0-9]+)\\z" (subseq location (length tags)))
        version))))

(defmethod latest-release (repository)
  (handler-case
      (let* ((location (latest-release-location repository))
             (version (release-version repository location)))
        (if version
            (values version location)
            (progn (log-warn :koya.releases "~a names no latest release" repository) nil)))
    ((or error sb-sys:deadline-timeout) (e)
      (log-warn :koya.releases "the latest release of ~a could not be read: ~a" repository e)
      nil)))
