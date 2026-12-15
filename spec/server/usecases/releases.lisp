(defpackage #:koya-spec/server/usecases/releases
  (:use #:cl #:rove)
  (:import-from #:koya-server/usecases/releases #:release-status)
  (:import-from #:koya-spec/server/fake-releases #:*releases*))
(in-package #:koya-spec/server/usecases/releases)

(defun status (version latest)
  (let ((*releases* (lambda (repository)
                      (and latest (values latest (format nil "~a/releases/tag/v~a" repository latest))))))
    (multiple-value-list (release-status version "https://example.com/koya"))))

(deftest a-version-is-compared-with-the-latest-release
  (ok (equal (status "1.0.2" "1.0.2") '(:current "1.0.2" "https://example.com/koya/releases/tag/v1.0.2")))
  (ok (equal (status "1.0.2" "1.1.0") '(:behind "1.1.0" "https://example.com/koya/releases/tag/v1.1.0")))
  (ok (eq (first (status "1.9.0" "1.10.0")) :behind) "by number, not by letter")
  (ok (eq (first (status "1.10.0" "1.9.0")) :current) "one not released yet is behind nothing")
  (ok (equal (status "1.0.2" nil) '(:unknown nil nil)) "and nothing is said of it when there is no answer"))
