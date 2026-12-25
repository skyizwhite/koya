(defpackage #:koya-spec/server/infra/env
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/env #:load-env-file #:env #:setting-warnings #:dev-mode)
  (:import-from #:koya-server/usecases/ports/config #:owner-secret)
  (:import-from #:koya-spec/server/overrides #:with-env))
(in-package #:koya-spec/server/infra/env)

(defun env-file (text)
  (let ((path (uiop:tmpize-pathname (merge-pathnames "koya-spec.env" (uiop:temporary-directory)))))
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string text out))
    path))

(deftest a-dotenv-file-fills-only-what-the-environment-leaves-unset
  (let ((path (env-file (format nil "KOYA_SPEC_SET=from-file~%KOYA_SPEC_BLANK=from-file~%KOYA_SPEC_UNSET=from-file~%"))))
    (unwind-protect
         (with-env (("KOYA_SPEC_SET" "from-environment") ("KOYA_SPEC_BLANK" ""))
           (sb-posix:unsetenv "KOYA_SPEC_UNSET")
           (load-env-file path)
           (ok (equal (env "KOYA_SPEC_SET") "from-environment")
               "a variable the server was started with keeps its value")
           (ok (equal (env "KOYA_SPEC_BLANK") "from-file")
               "a blank variable counts as unset, as the server reads it")
           (ok (equal (env "KOYA_SPEC_UNSET") "from-file")
               "an unset variable takes the file's value"))
      (sb-posix:unsetenv "KOYA_SPEC_UNSET")
      (delete-file path))))

(deftest no-dotenv-file-changes-nothing
  (with-env (("KOYA_SPEC_SET" "from-environment"))
    (load-env-file #p"/nonexistent/koya-spec.env")
    (ok (equal (env "KOYA_SPEC_SET") "from-environment"))))

(deftest a-short-secret-is-a-warning-and-no-secret-to-log-in-with
  (dolist (secret (list "" (make-string 31 :initial-element #\s)))
    (with-env (("KOYA_SECRET" secret))
      (ok (equal (setting-warnings)
                 '("KOYA_SECRET is shorter than 32 characters: logging in is off until it is replaced"))
          (format nil "~d characters are too few, and the server still starts" (length secret)))
      (ok (null (owner-secret)) "the use cases are given no secret")))
  (let ((secret (make-string 32 :initial-element #\s)))
    (with-env (("KOYA_SECRET" secret))
      (ok (null (setting-warnings)) "32 characters are enough")
      (ok (equal (owner-secret) secret)))))

(deftest dev-mode-is-koya-env-dev
  (with-env (("KOYA_ENV" "dev"))
    (ok (dev-mode)))
  (with-env (("KOYA_ENV" ""))
    (ng (dev-mode) "production by default")))
