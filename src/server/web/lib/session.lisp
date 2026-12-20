(defpackage #:koya-server/web/lib/session
  (:use #:cl)
  (:import-from #:lack/middleware/session/state/cookie #:cookie-state #:extract-sid)
  (:import-from #:koya-server/usecases/auth #:+session-seconds+)
  (:import-from #:koya-server/web/lib/http #:over-https-p)
  (:export #:session-cookie-state
           #:session-cookie-renewal-middleware))
(in-package #:koya-server/web/lib/session)

(defstruct (cookie-header-state (:include cookie-state)))

(defmethod extract-sid ((state cookie-header-state) env)
  (call-next-method state (list :headers (getf env :headers))))

(defun session-cookie-state ()
  (make-cookie-header-state :httponly t
                            :samesite :lax
                            :expires +session-seconds+
                            :secure (over-https-p)))

(defun session-cookie-renewal-middleware ()
  (lambda (app)
    (lambda (env)
      (let ((session (getf env :lack.session)))
        (when (and session (plusp (hash-table-count session)))
          (setf (getf (getf env :lack.session.options) :new-session) t)))
      (funcall app env))))
