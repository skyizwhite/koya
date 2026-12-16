(defpackage #:koya-spec/server/infra/github-releases
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/github-releases #:*call-seconds*)
  (:import-from #:koya-server/usecases/ports/releases #:latest-release)
  (:import-from #:koya-spec/server/infra/webhook-sender #:receive-once #:serve-once #:header)
  (:import-from #:koya-spec/server/logs #:logged)
  (:import-from #:koya-spec/server/places #:free-port)
  (:import-from #:bordeaux-threads-2 #:join-thread))
(in-package #:koya-spec/server/infra/github-releases)

(defun repository (port) (format nil "http://127.0.0.1:~a/koya" port))

(defun answered (path &key (status "302 Found"))
  (multiple-value-bind (port receiver)
      (receive-once "127.0.0.1" :status status :body ""
                                :location (and path (lambda (port) (format nil "~a~a" (repository port) path))))
    (multiple-value-bind (version url) (latest-release (repository port))
      (values version url (join-thread receiver) (repository port)))))

(defun quietly (thunk)
  (let ((result nil))
    (values (logged (lambda () (setf result (multiple-value-list (funcall thunk))))) result)))

(deftest the-latest-release-is-where-the-repository-says-it-is
  (multiple-value-bind (version url lines repository) (answered "/releases/tag/v1.10.2")
    (ok (equal version "1.10.2"))
    (ok (equal url (format nil "~a/releases/tag/v1.10.2" repository)) "with the page of its notes")
    (ok (string= (first lines) "HEAD /koya/releases/latest HTTP/1.1"))
    (ok (string= (header lines "User-Agent") "koya") "the call does not say which version is running")))

(deftest no-release-is-read-from-another-answer
  (flet ((unread (what path &rest args)
           (multiple-value-bind (log result) (quietly (lambda () (apply #'answered path args)))
             (ok (null (first result)) what)
             (ok (search "WARN" log) "and the log says so"))))
    (unread "a repository with no release points at its list" "/releases")
    (unread "a tag that is not a version" "/releases/tag/nightly")
    (unread "a tag that only starts as one" "/releases/tag/v1.2.3-rc.1")
    (unread "an answer that points nowhere" nil :status "200 OK")
    (unread "a refusal" nil :status "429 Too Many Requests"))
  (multiple-value-bind (port receiver)
      (receive-once "127.0.0.1" :status "302 Found" :body "" :location "https://elsewhere.example/releases/tag/v9.9.9")
    (ok (null (first (nth-value 1 (quietly (lambda () (latest-release (repository port)))))))
        "nor from another site")
    (join-thread receiver)))

(deftest an-unreachable-repository-is-not-waited-for
  (let ((*call-seconds* 1/2))
    (multiple-value-bind (log result) (quietly (lambda () (latest-release (repository (free-port)))))
      (ok (null (first result)) "nothing listens")
      (ok (search "could not be read" log))))
  (multiple-value-bind (port receiver) (serve-once (lambda (stream) (declare (ignore stream)) (sleep 2)))
    (let ((*call-seconds* 1/2)
          (start (get-internal-real-time)))
      (multiple-value-bind (log result) (quietly (lambda () (latest-release (repository port))))
        (ok (null (first result)) "it accepts and says nothing")
        (ok (search "could not be read" log))
        (ok (< (/ (- (get-internal-real-time) start) internal-time-units-per-second) 3/2))))
    (join-thread receiver)))
