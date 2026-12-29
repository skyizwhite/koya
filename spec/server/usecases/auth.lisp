(defpackage #:koya-spec/server/usecases/auth
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/overrides #:override #:restore-overrides)
  (:import-from #:koya-server/usecases/auth #:check-login #:turn-off-two-factor #:end-other-sessions)
  (:import-from #:koya-server/usecases/settings #:enable-totp #:totp-enabled-p)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/usecases/lib/totp #:totp #:generate-totp-secret)
  (:import-from #:koya-spec/server/logs #:logged)
  (:import-from #:koya-spec/server/threads #:at-once)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/schema #:deploy)
  (:import-from #:koya-core/schema #:make-schema #:make-model #:make-field))
(in-package #:koya-spec/server/usecases/auth)

(defparameter *secret* "auth-spec-secret-long-enough-to-log-in")
(defparameter *totp-secret* (generate-totp-secret))

(setup
  (override "KOYA_SECRET" *secret*)
  (connect-db ":memory:")
  (migrate)
  (enable-totp *totp-secret*))

(teardown
  (disconnect-db)
  (restore-overrides))

(defun code-at (time) (totp *totp-secret* :time time))

(defun wrong-code-at (time)
  (if (string= (code-at time) "000000") "111111" "000000"))

(deftest wrong-codes-are-limited-each-step
  (let ((time 1800000000))
    (dotimes (i 4)
      (ok (eq (check-login *secret* (wrong-code-at time) :time time) :wrong-code)))
    (ok (eq (check-login *secret* nil :time time) :wrong-code) "no code is a wrong one")
    (ok (eq (check-login *secret* (code-at time) :time time) :too-many-codes)
        "after five wrong codes, not even the right one is taken")
    (ok (eq (check-login "not the secret" (code-at time) :time (+ time 29)) :too-many-codes)
        "and a wrong secret is told the same, so the answer says nothing of the secret")
    (ok (eq (check-login *secret* (code-at (+ time 30)) :time (+ time 30)) t)
        "the next step takes codes again")))

(deftest fewer-wrong-codes-than-the-limit-stop-nothing
  (let ((time 1800000300))
    (dotimes (i 4)
      (check-login *secret* (wrong-code-at time) :time time))
    (ok (eq (check-login *secret* (code-at time) :time time) t))))

(deftest a-wrong-secret-counts-no-code
  (let ((time 1800000600))
    (dotimes (i 10)
      (ok (eq (check-login "not the secret" (wrong-code-at time) :time time) :wrong-secret)))
    (ok (eq (check-login *secret* (code-at time) :time time) t)
        "only someone who has the secret can spend the codes")))

(deftest a-login-is-logged-without-what-was-typed
  (let ((time 1900000000))
    (testing "a login, with a timestamp and its level"
      (let ((log (logged (lambda () (check-login *secret* (code-at time) :time time)))))
        (ok (cl-ppcre:scan "^\\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d:\\d\\d \\[INFO \\] <KOYA.AUTH>: the owner logged in$"
                           (string-right-trim '(#\Newline) log)))
        (ng (search *secret* log))))
    (testing "a refused one, naming what was wrong and neither the secret nor the code"
      (let ((log (logged (lambda () (check-login "typed-secret-that-is-wrong" (code-at time) :time time)))))
        (ok (search "[WARN ] <KOYA.AUTH>: a login was refused: wrong secret" log))
        (ng (search "typed-secret-that-is-wrong" log))
        (ng (search (code-at time) log)))
      (let* ((code (wrong-code-at (+ time 60)))
             (log (logged (lambda () (check-login *secret* code :time (+ time 60))))))
        (ok (search "[WARN ] <KOYA.AUTH>: a login was refused: wrong code" log))
        (ng (search *secret* log))
        (ng (search code log))))
    (testing "and one refused because the secret is too short to log in with"
      (let ((saved (uiop:getenv "KOYA_SECRET")))
        (setf (uiop:getenv "KOYA_SECRET") "short-secret")
        (unwind-protect
             (let ((log (logged (lambda () (check-login "short-secret" nil :time time)))))
               (ok (search "[WARN ] <KOYA.AUTH>: a login was refused: KOYA_SECRET is not set or is too short" log))
               (ng (search "short-secret" log)))
          (setf (uiop:getenv "KOYA_SECRET") saved))))
    (testing "and one refused for too many wrong codes"
      (let ((at (+ time 120)))
        (dotimes (i 5) (check-login *secret* (wrong-code-at at) :time at))
        (ok (search "[WARN ] <KOYA.AUTH>: a login was refused: too many wrong codes"
                    (logged (lambda () (check-login *secret* (code-at at) :time at)))))))))

(deftest logins-at-once-spend-no-more-codes-than-one-after-another
  (testing "wrong codes sent together are counted as if they came one by one"
    (let* ((time 2000000000)
           (outcomes (at-once 40 (lambda () (check-login *secret* (wrong-code-at time) :time time)))))
      (ok (= (count :wrong-code outcomes) 5) "five are read as wrong codes")
      (ok (= (count :too-many-codes outcomes) 35) "and every other is refused unread")))
  (testing "the right code sent together logs in once"
    (let* ((time 2000000300)
           (outcomes (at-once 40 (lambda () (check-login *secret* (code-at time) :time time)))))
      (ok (= (count t outcomes) 1) "one logs in")
      (ok (= (count :wrong-code outcomes) 5) "the code, once used, is a wrong one for the next five")
      (ok (= (count :too-many-codes outcomes) 34) "and every other is refused unread"))))

(deftest wrong-codes-for-turning-two-factor-off-are-limited-as-logins-are
  (let ((time 2100000000))
    (unwind-protect
         (progn
           (dotimes (i 5)
             (ok (eq (turn-off-two-factor (wrong-code-at time) :time time) :wrong-code)))
           (ok (eq (turn-off-two-factor (code-at time) :time time) :too-many-codes)
               "after five wrong codes, not even the right one turns it off")
           (ok (totp-enabled-p))
           (ok (eq (check-login *secret* (code-at time) :time time) t)
               "and logging in is not closed by them, for a session alone cannot close it")
           (ok (eq (turn-off-two-factor (code-at (+ time 30)) :time (+ time 30)) t)
               "the next step takes codes again")
           (ok (not (totp-enabled-p))))
      (enable-totp *totp-secret*)))
  (let ((time 2100000300))
    (unwind-protect
         (progn
           (dotimes (i 5)
             (check-login *secret* (wrong-code-at time) :time time))
           (ok (eq (turn-off-two-factor (code-at time) :time time) t)
               "nor do wrong codes at login close turning it off")
           (ok (not (totp-enabled-p))))
      (enable-totp *totp-secret*))))

(deftest turning-two-factor-off-at-once-turns-it-off-once
  (let* ((time 2100000600)
         (outcomes (at-once 10 (lambda () (turn-off-two-factor (code-at time) :time time)))))
    (unwind-protect
         (progn
           (ok (= 1 (count t outcomes)) "one of them turns it off")
           (ok (= 9 (count :off outcomes)) "and the others find it off, not a wrong code")
           (enable-totp *totp-secret*)
           (dotimes (i 4)
             (turn-off-two-factor (wrong-code-at time) :time time))
           (ok (eq (turn-off-two-factor (code-at time) :time time) t)
               "and they leave no wrong code counted, so four more still let the right one in"))
      (enable-totp *totp-secret*))))

(deftest two-factor-stays-on-while-an-inquiry-model-is-there
  (let ((time 2100000900))
    (create-space "inbox")
    (create-space "form")
    (dolist (space '("inbox" "form"))
      (deploy space (make-schema :models (list (make-model "contact" :inquiry (list (make-field :email :text))
                                                           :statuses '("New"))))))
    (multiple-value-bind (outcome spaces) (turn-off-two-factor (code-at time) :time time)
      (ok (eq outcome :inquiries))
      (ok (equal (sort spaces #'string<) '("form" "inbox")) "naming every space that has one"))
    (ok (totp-enabled-p))
    (dolist (space '("inbox" "form"))
      (deploy space (make-schema) :force t))
    (unwind-protect
         (ok (eq (turn-off-two-factor (code-at time) :time time) t) "once they are gone, it turns off")
      (enable-totp *totp-secret*))))

(deftest a-change-to-how-the-owner-logs-in-is-logged-without-the-code-or-the-secret
  (let ((time 2100001200))
    (unwind-protect
         (progn
           (let ((log (logged (lambda () (turn-off-two-factor (wrong-code-at time) :time time)))))
             (ok (search "[WARN ] <KOYA.AUTH>: turning two-factor login off was refused: wrong code" log))
             (ng (search (wrong-code-at time) log)))
           (dotimes (i 4) (turn-off-two-factor (wrong-code-at time) :time time))
           (ok (search "[WARN ] <KOYA.AUTH>: turning two-factor login off was refused: too many wrong codes"
                       (logged (lambda () (turn-off-two-factor (code-at time) :time time)))))
           (ok (search "[INFO ] <KOYA.AUTH>: two-factor login is turned off"
                       (logged (lambda () (turn-off-two-factor (code-at (+ time 30)) :time (+ time 30))))))
           (ok (string= (logged (lambda () (turn-off-two-factor (code-at time) :time time))) "")
               "turning it off when it is off changes nothing, and is not logged")
           (let ((log (logged (lambda () (enable-totp *totp-secret*)))))
             (ok (search "[INFO ] <KOYA.AUTH>: two-factor login is turned on" log))
             (ng (search *totp-secret* log))))
      (enable-totp *totp-secret*)))
  (let ((log (logged (lambda () (end-other-sessions "probe-session")))))
    (ok (search "[INFO ] <KOYA.AUTH>: every other session was ended" log))
    (ng (search "probe-session" log))))
