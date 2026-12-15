(defpackage #:koya-spec/server/usecases/releases
  (:use #:cl #:rove)
  (:import-from #:koya-server/usecases/releases #:release-status #:*answer-seconds*)
  (:import-from #:koya-spec/server/fake-releases #:call-with-releases #:call-with-latest #:until))
(in-package #:koya-spec/server/usecases/releases)

(defun answered (version)
  (until (lambda ()
           (let ((status (multiple-value-list (release-status version "https://example.com/koya"))))
             (and (not (eq (first status) :asking)) status)))))

(defun status (version latest)
  (call-with-latest latest (lambda () (answered version))))

(deftest a-version-is-compared-with-the-latest-release
  (ok (equal (status "1.0.2" "1.0.2") '(:current "1.0.2" "https://example.com/koya/releases/tag/v1.0.2")))
  (ok (equal (status "1.0.2" "1.1.0") '(:behind "1.1.0" "https://example.com/koya/releases/tag/v1.1.0")))
  (ok (eq (first (status "1.9.0" "1.10.0")) :behind) "by number, not by letter")
  (ok (eq (first (status "1.10.0" "1.9.0")) :current) "one not released yet is behind nothing")
  (ok (equal (status "1.0.2" nil) '(:unknown nil nil)) "and nothing is said of it when there is no answer"))

(deftest nobody-waits-for-the-latest-release
  (let ((calls 0) (go nil))
    (call-with-releases
     (lambda (repository)
       (incf calls)
       (until (lambda () go))
       (values "1.1.0" repository))
     (lambda ()
       (ok (eq (release-status "1.0.2" "r") :asking) "it is told while the answer is still to come")
       (ok (eq (release-status "1.0.2" "r") :asking))
       (setf go t)
       (ok (eq (first (answered "1.0.2")) :behind) "and the answer is there once it has come")
       (ok (= calls 1) "to whoever asked meanwhile too")
       (answered "1.0.2")
       (ok (= calls 1) "it is kept a while")
       (let ((*answer-seconds* 0))
         (ok (eq (release-status "1.0.2" "r") :asking) "and then asked for again"))
       (answered "1.0.2")
       (ok (= calls 2))))))
