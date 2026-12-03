(defpackage #:koya-spec/server/infra/env
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/env #:load-env-file #:env)
  (:import-from #:koya-spec/server/main #:with-env))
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
