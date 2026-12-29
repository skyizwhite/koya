(defpackage #:koya-server/usecases/auth
  (:use #:cl)
  (:import-from #:ironclad
                #:constant-time-equal)
  (:import-from #:babel
                #:string-to-octets)
  (:import-from #:koya-server/usecases/ports/config
                #:owner-secret)
  (:import-from #:koya-server/usecases/settings
                #:totp-enabled-p #:totp-code-valid-p #:wrong-codes #:count-wrong-code #:disable-totp)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction #:call-with-stopped-store)
  (:import-from #:koya-server/usecases/schema #:spaces-with-inquiries)
  (:import-from #:koya-server/usecases/ports/sessions
                #:make-session-store #:delete-sessions #:+session-seconds+)
  (:import-from #:koya-server/usecases/lib/totp #:unix-now)
  (:import-from #:koya-server/log #:log-info #:log-warn)
  (:export #:secure-string=
           #:logging-in-on-p
           #:check-login
           #:turn-off-two-factor
           #:disable-two-factor
           #:end-other-sessions
           #:make-session-store
           #:+session-seconds+))
(in-package #:koya-server/usecases/auth)

(defun secure-string= (a b)
  (and (stringp a) (stringp b)
       (= (length a) (length b))
       (constant-time-equal (string-to-octets a :encoding :utf-8) (string-to-octets b :encoding :utf-8))))

(defun logging-in-on-p ()
  (and (owner-secret) t))

(defparameter +wrong-codes-per-step+ 5)

(defun codes-closed-p (attempt time)
  (>= (wrong-codes attempt time) +wrong-codes-per-step+))

(defun code-outcome (attempt code time)
  (cond ((totp-code-valid-p code :time time) t)
        (t (count-wrong-code attempt time) :wrong-code)))

(defun login-outcome (secret code time)
  (cond ((not (logging-in-on-p)) :short-secret)
        ((and (totp-enabled-p) (codes-closed-p :login time)) :too-many-codes)
        ((not (secure-string= secret (owner-secret))) :wrong-secret)
        ((not (totp-enabled-p)) t)
        (t (code-outcome :login code time))))

(defun log-login (outcome)
  (case outcome
    ((t) (log-info :koya.auth "the owner logged in"))
    (:short-secret (log-warn :koya.auth "a login was refused: KOYA_SECRET is not set or is too short"))
    (:too-many-codes (log-warn :koya.auth "a login was refused: too many wrong codes"))
    (:wrong-secret (log-warn :koya.auth "a login was refused: wrong secret"))
    (:wrong-code (log-warn :koya.auth "a login was refused: wrong code"))))

(defun check-login (secret code &key (time (unix-now)))
  (let ((outcome (with-transaction (login-outcome secret code time))))
    (log-login outcome)
    outcome))

(defun turn-off-outcome (code keep-session time)
  (if (not (totp-enabled-p))
      :off
      (let ((guarded (spaces-with-inquiries)))
        (cond (guarded (values :inquiries guarded))
              ((codes-closed-p :turn-off time) :too-many-codes)
              (t (let ((outcome (code-outcome :turn-off code time)))
                   (when (eq outcome t)
                     (disable-totp :keep-session keep-session))
                   outcome))))))

(defun log-turn-off (outcome)
  (case outcome
    ((t) (log-info :koya.auth "two-factor login is turned off"))
    (:too-many-codes (log-warn :koya.auth "turning two-factor login off was refused: too many wrong codes"))
    (:wrong-code (log-warn :koya.auth "turning two-factor login off was refused: wrong code"))))

(defun turn-off-two-factor (code &key keep-session (time (unix-now)))
  (multiple-value-bind (outcome spaces) (with-transaction (turn-off-outcome code keep-session time))
    (log-turn-off outcome)
    (values outcome spaces)))

(defun disable-two-factor ()
  (call-with-stopped-store
   (lambda ()
     (with-transaction
       (when (totp-enabled-p)
         (disable-totp)
         t)))))

(defun end-other-sessions (session-id)
  (delete-sessions :except session-id)
  (log-info :koya.auth "every other session was ended"))
